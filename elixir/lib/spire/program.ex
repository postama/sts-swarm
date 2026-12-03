defmodule Spire.Program do
  @moduledoc """
  Composes resource effects without introducing a new operation for every combination.
  This is the rule interpreter, not yet the combat phase or legal-action engine.
  """
  alias Spire.{
    Autoplay,
    CardCopy,
    CardAttachment,
    HistoryCopy,
    CardHistory,
    CardSupply,
    Summon,
    EnemyEscape,
    CardReplay,
    VirtualAttack,
    Shivs,
    Poison,
    Orbs,
    FinishCard,
    FinishScry,
    CardFilter,
    CardCost,
    CardEconomy,
    HpLossGuard,
    Catalog,
    CardMove,
    CardRetention,
    CardCostGrant,
    ChooseCards,
    ChooseEnemy,
    ChoosePlayer,
    ChooseOption,
    Choices,
    Draw,
    DrawBranch,
    DrawAndPlay,
    DieAbilityCopy,
    DefeatBonus,
    DrawControl,
    Deferred,
    TimedPower,
    Condition,
    Effect,
    EnemySelection,
    Hits,
    SelectedHits,
    PowerChange,
    PotionReward,
    RunItemHandoff,
    Quantity,
    Resolver,
    State,
    Scry,
    Shuffle,
    StanceChange,
    Target
  }

  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]

  def reaction_checkpoint, do: %__MODULE__{op: :reaction_checkpoint, arguments: []}

  @type rule ::
          VirtualAttack.t()
          | Shivs.t()
          | Poison.t()
          | Orbs.t()
          | Autoplay.t()
          | CardCopy.t()
          | CardAttachment.t()
          | HistoryCopy.t()
          | CardHistory.t()
          | CardSupply.t()
          | Summon.t()
          | EnemyEscape.t()
          | CardReplay.t()
          | FinishCard.t()
          | FinishScry.t()
          | Effect.t()
          | CardMove.t()
          | CardRetention.t()
          | CardEconomy.t()
          | HpLossGuard.t()
          | CardCostGrant.t()
          | Scry.t()
          | PowerChange.t()
          | ChooseCards.t()
          | ChooseEnemy.t()
          | ChoosePlayer.t()
          | ChooseOption.t()
          | Deferred.t()
          | TimedPower.t()
          | DrawControl.t()
          | Shuffle.t()
          | DrawBranch.t()
          | DefeatBonus.t()
          | SelectedHits.t()
          | StanceChange.t()
          | t()
  @type t :: %__MODULE__{op: atom(), arguments: list()}

  def sequence(rules) when is_list(rules) do
    Enum.each(rules, &rule!/1)
    %__MODULE__{op: :sequence, arguments: rules}
  end

  @doc "Grants Strength now and removes the actual increase on the given lifecycle event."
  def temporary_strength(owner, %Quantity{unit: :strength} = amount, event \\ :turn_end) do
    strength = Quantity.resource(owner, :strength)
    saved = Quantity.saved(:strength)
    gained = Quantity.subtract(strength, saved)

    expiration =
      Deferred.new(Spire.Trigger.new(event, Effect.lose_strength(owner, saved), actor: owner))

    snapshot(
      strength,
      sequence([
        Effect.gain_strength(owner, amount),
        snapshot(
          gained,
          conditional(Condition.compare(:gt, saved, Quantity.literal(:strength, 0)), expiration)
        )
      ])
    )
  end

  def conditional(%Condition{} = condition, yes, no \\ sequence([])) do
    rule!(yes)
    rule!(no)
    %__MODULE__{op: :conditional, arguments: [condition, yes, no]}
  end

  @doc "Snapshots living selected enemies; each body binds chosen_enemy in its own scope."
  def each_enemy(%EnemySelection{} = selection, body) do
    _ = EnemySelection.mechanics(selection)
    rule!(body)
    %__MODULE__{op: :each_enemy, arguments: [selection, body]}
  end

  @doc "Count is evaluated once on entry; effect quantities are evaluated on each iteration."
  def repeat(%Quantity{unit: :count} = count, body) do
    rule!(body)
    %__MODULE__{op: :repeat, arguments: [count, body]}
  end

  @doc "Evaluates once on entry; saved quantities in the body refer to this typed value."
  def snapshot(%Quantity{} = quantity, body) do
    rule!(body)
    %__MODULE__{op: :snapshot, arguments: [quantity, body]}
  end

  @doc "Transfers a public-zone batch, or Exhausts the draw pile top first."
  def transfer_all(owner, from, to, reason \\ :effect, options \\ []) do
    unless (from in [:hand, :discard, :exhaust] and to in [:discard, :exhaust] and from != to) or
             {from, to, reason} == {:draw, :exhaust, :effect},
           do:
             raise(
               ArgumentError,
               "bulk transfers require a public transfer or draw-pile Exhaust"
             )

    _ = CardMove.new(owner, Spire.CardRef.relative(:chosen), from, to, reason)
    filter = Keyword.get(options, :filter, CardFilter.all([]))
    unless is_struct(filter, CardFilter), do: raise(ArgumentError, "invalid bulk-transfer filter")
    order_by = Keyword.get(options, :order_by, :source)
    unless order_by in [:source, :energy_desc], do: raise(ArgumentError, "invalid transfer order")
    %__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter, order_by]}
  end

  def hits(source, targets, amounts, count \\ Quantity.literal(:count, 1), options \\ []) do
    kind = Keyword.get(options, :kind, :ordinary)

    valid_targets =
      is_struct(targets, EnemySelection) or
        (is_list(targets) and targets != [] and Enum.all?(targets, &Target.valid?/1) and
           length(Enum.uniq(targets)) == length(targets))

    if is_struct(targets, EnemySelection), do: EnemySelection.mechanics(targets)

    unless Target.valid?(source) and valid_targets and
             is_list(amounts) and amounts != [] and
             Enum.all?(amounts, &match?(%Quantity{unit: :damage}, &1)) and
             match?(%Quantity{unit: :count}, count) and kind in [:ordinary, :shiv_token] and
             Keyword.keys(options) -- [:kind] == [] do
      raise ArgumentError, "invalid hit group"
    end

    %__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]}
  end

  def run(%State{} = state, rule, options \\ []) do
    if state.pending_choice,
      do: raise(ArgumentError, "resolve the pending choice before running another program")

    rule!(rule)

    mode = %{
      combat: Keyword.get(options, :combat, false),
      preview: false,
      catalog: Keyword.get(options, :catalog)
    }

    finalize_execution(execute(state, rule, [], mode), mode)
  end

  def preview(%State{} = state, rule, options \\ []) do
    case preview_transition(state, rule, options) do
      {next, trace} ->
        Choices.result(next, trace)

      {:chance, next, trace, effect} ->
        %{
          status: :requires_chance,
          observation: State.observe(next),
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  @doc false
  def preview_transition(%State{} = state, rule, options \\ []) do
    if state.pending_choice,
      do: raise(ArgumentError, "resolve the pending choice before previewing another program")

    rule!(rule)

    mode = %{
      combat: Keyword.get(options, :combat, false),
      preview: true,
      catalog: Keyword.get(options, :catalog)
    }

    finalize_execution(execute(state, rule, [], mode), mode)
  end

  defp finalize_execution({:reactions, state, trace, rest}, mode) do
    frame = %{body: sequence(rest), catalog: mode.catalog, combat: mode.combat}
    frames = [frame | state.reaction_continuations]

    request =
      if state.run_item_request,
        do: %{state.run_item_request | suspended_frames: length(frames)}

    next = %{state | reaction_continuations: frames, run_item_request: request}
    {next, Enum.reverse(trace)}
  end

  defp finalize_execution({state, trace}, _mode), do: {state, Enum.reverse(trace)}

  defp finalize_execution({:chance, state, trace, effect}, _mode),
    do: {:chance, state, Enum.reverse(trace), effect}

  @doc "Resumes explicit reaction checkpoints after choices and queued abilities settle."
  def resume_after_reactions(state, options \\ [])

  def resume_after_reactions(%State{run_item_request: %RunItemHandoff{}} = state, _options),
    do: {state, []}

  def resume_after_reactions(state, options) do
    case state.reaction_continuations do
      [] ->
        {state, []}

      [frame | rest] ->
        terminal = frame.combat and State.outcome(state) != :ongoing

        if is_nil(state.pending_choice) and (state.reactions.pending == [] or terminal) do
          state = %{state | reaction_continuations: rest}

          run_options = [
            catalog: frame.catalog || Keyword.get(options, :catalog),
            combat: frame.combat
          ]

          result =
            if Keyword.get(options, :preview, false),
              do: preview_transition(state, frame.body, run_options),
              else: run(state, frame.body, run_options)

          after_result(result, options)
        else
          {state, []}
        end
    end
  end

  @doc false
  def after_result({next, trace}, options) do
    case resume_after_reactions(next, options) do
      {done, more} -> {done, trace ++ more}
      {:chance, done, more, effect} -> {:chance, done, trace ++ more, effect}
    end
  end

  def after_result({:chance, _, _, _} = chance, _options), do: chance

  def append_completion(%State{reaction_continuations: [frame | rest]} = state, rule) do
    frame = %{frame | body: sequence([frame.body, rule])}
    %{state | reaction_continuations: [frame | rest]}
  end

  def bind_targets(%__MODULE__{op: :reaction_checkpoint} = rule, _bindings), do: rule

  def bind_targets(%Effect{} = effect, bindings), do: Effect.bind_targets(effect, bindings)

  def bind_targets(%HpLossGuard{} = rule, bindings), do: HpLossGuard.bind_targets(rule, bindings)

  def bind_targets(%CardEconomy{} = rule, bindings), do: CardEconomy.bind_targets(rule, bindings)

  def bind_targets(%Orbs{} = rule, bindings), do: Orbs.bind_targets(rule, bindings)

  def bind_targets(%StanceChange{} = rule, bindings),
    do: StanceChange.bind_targets(rule, bindings)

  def bind_targets(%VirtualAttack{} = rule, bindings),
    do: VirtualAttack.bind_targets(rule, bindings)

  def bind_targets(%Shivs{} = rule, bindings), do: Shivs.bind_targets(rule, bindings)
  def bind_targets(%Poison{} = rule, _bindings), do: rule

  def bind_targets(%CardCopy{} = rule, bindings), do: CardCopy.bind_targets(rule, bindings)
  def bind_targets(%EnemyEscape{} = rule, bindings), do: EnemyEscape.bind_targets(rule, bindings)

  def bind_targets(%Summon{} = rule, bindings), do: Summon.bind_targets(rule, bindings)

  def bind_targets(%CardSupply{} = rule, bindings), do: CardSupply.bind_targets(rule, bindings)

  def bind_targets(%CardHistory{} = rule, bindings), do: CardHistory.bind_targets(rule, bindings)

  def bind_targets(%HistoryCopy{} = rule, bindings), do: HistoryCopy.bind_targets(rule, bindings)

  def bind_targets(%CardAttachment{} = rule, bindings),
    do: CardAttachment.bind_targets(rule, bindings)

  def bind_targets(%CardReplay{} = rule, bindings), do: CardReplay.bind_targets(rule, bindings)

  def bind_targets(%Autoplay{} = rule, bindings), do: Autoplay.bind_targets(rule, bindings)
  def bind_targets(%FinishScry{} = rule, bindings), do: FinishScry.bind_targets(rule, bindings)
  def bind_targets(%FinishCard{} = rule, bindings), do: FinishCard.bind_targets(rule, bindings)

  def bind_targets(%Scry{} = rule, bindings), do: Scry.bind_targets(rule, bindings)

  def bind_targets(%CardCostGrant{} = rule, bindings),
    do: CardCostGrant.bind_targets(rule, bindings)

  def bind_targets(%CardRetention{} = rule, bindings),
    do: CardRetention.bind_targets(rule, bindings)

  def bind_targets(%DrawControl{} = rule, bindings), do: DrawControl.bind_targets(rule, bindings)
  def bind_targets(%Shuffle{} = rule, bindings), do: Shuffle.bind_targets(rule, bindings)
  def bind_targets(%Deferred{} = rule, bindings), do: Deferred.bind_targets(rule, bindings)

  def bind_targets(%SelectedHits{} = rule, bindings),
    do: SelectedHits.bind_targets(rule, bindings)

  def bind_targets(%DefeatBonus{} = rule, bindings), do: DefeatBonus.bind_targets(rule, bindings)

  def bind_targets(%RunItemHandoff{} = rule, bindings),
    do: RunItemHandoff.bind_targets(rule, bindings)

  def bind_targets(%PotionReward{} = rule, bindings),
    do: PotionReward.bind_targets(rule, bindings)

  def bind_targets(%DieAbilityCopy{} = rule, bindings),
    do: DieAbilityCopy.bind_targets(rule, bindings)

  def bind_targets(%DrawAndPlay{} = rule, bindings), do: DrawAndPlay.bind_targets(rule, bindings)

  def bind_targets(%DrawBranch{} = rule, bindings), do: DrawBranch.bind_targets(rule, bindings)
  def bind_targets(%TimedPower{} = rule, bindings), do: TimedPower.bind_targets(rule, bindings)
  def bind_targets(%CardMove{} = move, bindings), do: CardMove.bind_targets(move, bindings)

  def bind_targets(%ChooseCards{} = choice, bindings),
    do: ChooseCards.bind_targets(choice, bindings)

  def bind_targets(%ChooseOption{} = rule, bindings),
    do: ChooseOption.bind_targets(rule, bindings)

  def bind_targets(%ChoosePlayer{} = rule, bindings),
    do: ChoosePlayer.bind_targets(rule, bindings)

  def bind_targets(%ChooseEnemy{} = choice, bindings),
    do: ChooseEnemy.bind_targets(choice, bindings)

  def bind_targets(%PowerChange{} = change, bindings),
    do: PowerChange.bind_targets(change, bindings)

  def bind_targets(%__MODULE__{op: :sequence, arguments: rules}, bindings),
    do: sequence(Enum.map(rules, &bind_targets(&1, bindings)))

  def bind_targets(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}, bindings),
    do:
      conditional(
        Condition.bind_targets(condition, bindings),
        bind_targets(yes, bindings),
        bind_targets(no, bindings)
      )

  def bind_targets(%__MODULE__{op: :each_enemy, arguments: [selection, body]}, bindings),
    do:
      each_enemy(
        EnemySelection.bind_targets(selection, bindings),
        bind_targets(body, Map.put(bindings, :chosen_enemy, Target.relative(:chosen_enemy)))
      )

  def bind_targets(%__MODULE__{op: :repeat, arguments: [count, body]}, bindings),
    do: repeat(Quantity.bind_targets(count, bindings), bind_targets(body, bindings))

  def bind_targets(%__MODULE__{op: :snapshot, arguments: [quantity, body]}, bindings),
    do: snapshot(Quantity.bind_targets(quantity, bindings), bind_targets(body, bindings))

  def bind_targets(
        %__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter, order_by]},
        bindings
      ),
      do:
        transfer_all(Target.bind(owner, bindings), from, to, reason,
          filter: filter,
          order_by: order_by
        )

  def bind_targets(
        %__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]},
        bindings
      ),
      do:
        hits(
          Target.bind(source, bindings),
          bind_hit_targets(targets, bindings),
          Enum.map(amounts, &Quantity.bind_targets(&1, bindings)),
          Quantity.bind_targets(count, bindings),
          kind: kind
        )

  def bind(%__MODULE__{op: :reaction_checkpoint} = rule, _amount), do: rule

  def bind(%Effect{} = effect, amount),
    do: %{effect | amount: Quantity.bind(effect.amount, amount)}

  def bind(%Deferred{} = rule, amount), do: Deferred.bind(rule, amount)
  def bind(%SelectedHits{} = rule, amount), do: SelectedHits.bind(rule, amount)
  def bind(%DefeatBonus{} = rule, amount), do: DefeatBonus.bind(rule, amount)

  def bind(%RunItemHandoff{} = rule, _amount), do: rule

  def bind(%PotionReward{} = rule, amount), do: PotionReward.bind(rule, amount)

  def bind(%DieAbilityCopy{} = rule, amount), do: DieAbilityCopy.bind(rule, amount)

  def bind(%DrawAndPlay{} = rule, amount), do: DrawAndPlay.bind(rule, amount)

  def bind(%DrawBranch{} = rule, amount), do: DrawBranch.bind(rule, amount)

  def bind(%TimedPower{} = rule, amount),
    do: %{rule | remaining: Quantity.bind(rule.remaining, amount)}

  def bind(%VirtualAttack{} = rule, amount), do: VirtualAttack.bind(rule, amount)
  def bind(%Shivs{} = rule, amount), do: Shivs.bind(rule, amount)
  def bind(%Poison{} = rule, _amount), do: rule
  def bind(%CardCopy{} = rule, amount), do: CardCopy.bind(rule, amount)
  def bind(%EnemyEscape{} = rule, _amount), do: rule

  def bind(%Summon{} = rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}

  def bind(%CardSupply{} = rule, amount), do: CardSupply.bind(rule, amount)
  def bind(%CardHistory{} = rule, _amount), do: rule
  def bind(%HistoryCopy{} = rule, amount), do: HistoryCopy.bind(rule, amount)
  def bind(%CardAttachment{} = rule, amount), do: CardAttachment.bind(rule, amount)
  def bind(%CardReplay{} = rule, amount), do: CardReplay.bind(rule, amount)

  def bind(%Autoplay{} = rule, amount), do: Autoplay.bind(rule, amount)
  def bind(%FinishScry{} = rule, _amount), do: rule
  def bind(%FinishCard{} = rule, _amount), do: rule

  def bind(%Scry{} = rule, amount), do: Scry.bind(rule, amount)

  def bind(%CardCostGrant{} = rule, amount), do: CardCostGrant.bind(rule, amount)

  def bind(%CardRetention{} = rule, _amount), do: rule

  def bind(%DrawControl{} = rule, _amount), do: rule
  def bind(%Shuffle{} = rule, _amount), do: rule
  def bind(%HpLossGuard{} = rule, amount), do: HpLossGuard.bind(rule, amount)
  def bind(%CardEconomy{} = rule, amount), do: CardEconomy.bind(rule, amount)
  def bind(%Orbs{} = rule, amount), do: Orbs.bind(rule, amount)
  def bind(%StanceChange{} = rule, _amount), do: rule

  def bind(%CardMove{} = move, _amount), do: move
  def bind(%ChooseCards{} = choice, amount), do: ChooseCards.bind(choice, amount)
  def bind(%ChooseOption{} = rule, amount), do: ChooseOption.bind(rule, amount)

  def bind(%ChoosePlayer{} = rule, amount), do: ChoosePlayer.bind(rule, amount)
  def bind(%ChooseEnemy{} = choice, amount), do: ChooseEnemy.bind(choice, amount)

  def bind(%PowerChange{} = change, amount),
    do: %{change | amount: Quantity.bind(change.amount, amount)}

  def bind(%__MODULE__{op: :sequence, arguments: rules}, amount),
    do: sequence(Enum.map(rules, &bind(&1, amount)))

  def bind(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}, amount),
    do: conditional(Condition.bind(condition, amount), bind(yes, amount), bind(no, amount))

  def bind(%__MODULE__{op: :each_enemy, arguments: [selection, body]}, amount),
    do: each_enemy(selection, bind(body, amount))

  def bind(%__MODULE__{op: :repeat, arguments: [count, body]}, amount),
    do: repeat(Quantity.bind(count, amount), bind(body, amount))

  def bind(%__MODULE__{op: :snapshot, arguments: [quantity, body]}, amount),
    do: snapshot(Quantity.bind(quantity, amount), bind(body, amount))

  def bind(%__MODULE__{op: :transfer_all} = rule, _amount), do: rule

  def bind(%__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]}, amount),
    do:
      hits(
        source,
        targets,
        Enum.map(amounts, &Quantity.bind(&1, amount)),
        Quantity.bind(count, amount),
        kind: kind
      )

  def bind_context(rule, context), do: bind_play(rule, context)

  def bind_play(%__MODULE__{op: :reaction_checkpoint} = rule, _context), do: rule

  def bind_play(%Effect{} = effect, context),
    do: %{effect | amount: Quantity.bind_play(effect.amount, context)}

  def bind_play(%Deferred{} = rule, context), do: Deferred.bind_context(rule, context)
  def bind_play(%SelectedHits{} = rule, context), do: SelectedHits.bind_context(rule, context)
  def bind_play(%DefeatBonus{} = rule, context), do: DefeatBonus.bind_context(rule, context)

  def bind_play(%RunItemHandoff{} = rule, _context), do: rule

  def bind_play(%PotionReward{} = rule, context), do: PotionReward.bind_context(rule, context)

  def bind_play(%DieAbilityCopy{} = rule, context), do: DieAbilityCopy.bind_context(rule, context)

  def bind_play(%DrawAndPlay{} = rule, context), do: DrawAndPlay.bind_context(rule, context)

  def bind_play(%DrawBranch{} = rule, context), do: DrawBranch.bind_context(rule, context)
  def bind_play(%TimedPower{} = rule, context), do: TimedPower.bind_context(rule, context)
  def bind_play(%VirtualAttack{} = rule, context), do: VirtualAttack.bind_context(rule, context)
  def bind_play(%Shivs{} = rule, context), do: Shivs.bind_context(rule, context)
  def bind_play(%Poison{} = rule, _context), do: rule
  def bind_play(%CardCopy{} = rule, context), do: CardCopy.bind_context(rule, context)

  def bind_play(%EnemyEscape{} = rule, _context), do: rule

  def bind_play(%Summon{} = rule, context),
    do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def bind_play(%CardSupply{} = rule, context), do: CardSupply.bind_context(rule, context)
  def bind_play(%CardHistory{} = rule, _context), do: rule
  def bind_play(%HistoryCopy{} = rule, context), do: HistoryCopy.bind_context(rule, context)
  def bind_play(%CardAttachment{} = rule, context), do: CardAttachment.bind_context(rule, context)
  def bind_play(%CardReplay{} = rule, _context), do: rule

  def bind_play(%Autoplay{} = rule, context), do: Autoplay.bind_context(rule, context)
  def bind_play(%FinishScry{} = rule, _context), do: rule
  def bind_play(%FinishCard{} = rule, _context), do: rule

  def bind_play(%Scry{} = rule, context), do: Scry.bind_context(rule, context)

  def bind_play(%CardCostGrant{} = rule, context), do: CardCostGrant.bind_context(rule, context)

  def bind_play(%CardRetention{} = rule, _context), do: rule

  def bind_play(%DrawControl{} = rule, _context), do: rule
  def bind_play(%Shuffle{} = rule, _context), do: rule
  def bind_play(%HpLossGuard{} = rule, context), do: HpLossGuard.bind_context(rule, context)
  def bind_play(%CardEconomy{} = rule, context), do: CardEconomy.bind_context(rule, context)
  def bind_play(%Orbs{} = rule, context), do: Orbs.bind_context(rule, context)
  def bind_play(%StanceChange{} = rule, _context), do: rule

  def bind_play(%PowerChange{} = change, context),
    do: %{change | amount: Quantity.bind_context(change.amount, context)}

  def bind_play(%CardMove{} = move, _context), do: move
  def bind_play(%ChooseCards{} = choice, context), do: ChooseCards.bind_context(choice, context)
  def bind_play(%ChooseOption{} = rule, context), do: ChooseOption.bind_context(rule, context)

  def bind_play(%ChoosePlayer{} = rule, context), do: ChoosePlayer.bind_context(rule, context)
  def bind_play(%ChooseEnemy{} = choice, context), do: ChooseEnemy.bind_context(choice, context)

  def bind_play(%__MODULE__{op: :sequence, arguments: rules}, context),
    do: sequence(Enum.map(rules, &bind_play(&1, context)))

  def bind_play(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}, context),
    do:
      conditional(
        Condition.bind_play(condition, context),
        bind_play(yes, context),
        bind_play(no, context)
      )

  def bind_play(%__MODULE__{op: :each_enemy, arguments: [selection, body]}, context),
    do: each_enemy(selection, bind_play(body, context))

  def bind_play(%__MODULE__{op: :repeat, arguments: [count, body]}, context),
    do: repeat(Quantity.bind_play(count, context), bind_play(body, context))

  def bind_play(%__MODULE__{op: :transfer_all} = rule, _context), do: rule

  def bind_play(%__MODULE__{op: :snapshot, arguments: [quantity, body]}, context),
    do:
      snapshot(
        Quantity.bind_play(quantity, context),
        bind_play(body, Map.delete(context, :saved_quantity))
      )

  def bind_play(
        %__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]},
        context
      ) do
    count = Quantity.bind_play(count, context)

    hits(
      source,
      targets,
      bind_card_hit_amounts(source, amounts, kind, context),
      count,
      kind: kind
    )
  end

  @doc false
  def bind_card_hit_amounts(source, amounts, kind, context) do
    amounts = Enum.map(amounts, &Quantity.bind_play(&1, context))

    case Map.get(context, :card_bonus_context) do
      %{owner: ^source, traits: %{kind: :attack} = traits} = bonus when kind == :ordinary ->
        if Map.get(context, :defer_card_context, false),
          do: amounts,
          else:
            Enum.map(amounts, fn amount ->
              Quantity.add(
                amount,
                Quantity.card_bonus(source, traits, :damage, Map.get(bonus, :fixed_zero, false))
              )
            end)

      _ ->
        amounts
    end
  end

  def mechanics(%Effect{} = effect), do: Effect.mechanics(effect)
  def mechanics(%HpLossGuard{} = rule), do: HpLossGuard.mechanics(rule)
  def mechanics(%CardEconomy{} = rule), do: CardEconomy.mechanics(rule)
  def mechanics(%Orbs{} = rule), do: Orbs.mechanics(rule)
  def mechanics(%StanceChange{} = rule), do: StanceChange.mechanics(rule)
  def mechanics(%Deferred{} = rule), do: Deferred.mechanics(rule)
  def mechanics(%SelectedHits{} = rule), do: SelectedHits.mechanics(rule)
  def mechanics(%DefeatBonus{} = rule), do: DefeatBonus.mechanics(rule)

  def mechanics(%RunItemHandoff{} = rule), do: RunItemHandoff.mechanics(rule)

  def mechanics(%PotionReward{} = rule), do: PotionReward.mechanics(rule)

  def mechanics(%DieAbilityCopy{} = rule), do: DieAbilityCopy.mechanics(rule)

  def mechanics(%DrawAndPlay{} = rule), do: DrawAndPlay.mechanics(rule)

  def mechanics(%DrawBranch{} = rule), do: DrawBranch.mechanics(rule)
  def mechanics(%TimedPower{} = rule), do: TimedPower.mechanics(rule)
  def mechanics(%VirtualAttack{} = rule), do: VirtualAttack.mechanics(rule)
  def mechanics(%Shivs{} = rule), do: Shivs.mechanics(rule)
  def mechanics(%Poison{} = rule), do: Poison.mechanics(rule)
  def mechanics(%CardCopy{} = rule), do: CardCopy.mechanics(rule)
  def mechanics(%EnemyEscape{} = rule), do: EnemyEscape.mechanics(rule)
  def mechanics(%Summon{} = rule), do: Summon.mechanics(rule)
  def mechanics(%CardSupply{} = rule), do: CardSupply.mechanics(rule)
  def mechanics(%CardHistory{} = rule), do: CardHistory.mechanics(rule)
  def mechanics(%HistoryCopy{} = rule), do: HistoryCopy.mechanics(rule)
  def mechanics(%CardAttachment{} = rule), do: CardAttachment.mechanics(rule)
  def mechanics(%CardReplay{} = rule), do: CardReplay.mechanics(rule)

  def mechanics(%Autoplay{} = rule), do: Autoplay.mechanics(rule)
  def mechanics(%FinishScry{} = rule), do: FinishScry.mechanics(rule)
  def mechanics(%FinishCard{} = rule), do: FinishCard.mechanics(rule)

  def mechanics(%Scry{} = rule), do: Scry.mechanics(rule)

  def mechanics(%CardCostGrant{} = rule), do: CardCostGrant.mechanics(rule)

  def mechanics(%CardRetention{} = rule), do: CardRetention.mechanics(rule)

  def mechanics(%DrawControl{} = rule), do: DrawControl.mechanics(rule)
  def mechanics(%Shuffle{} = rule), do: Shuffle.mechanics(rule)
  def mechanics(%CardMove{} = move), do: CardMove.mechanics(move)
  def mechanics(%ChooseCards{} = choice), do: ChooseCards.mechanics(choice)
  def mechanics(%ChooseOption{} = rule), do: ChooseOption.mechanics(rule)

  def mechanics(%ChoosePlayer{} = rule), do: ChoosePlayer.mechanics(rule)
  def mechanics(%ChooseEnemy{} = choice), do: ChooseEnemy.mechanics(choice)
  def mechanics(%PowerChange{} = change), do: PowerChange.mechanics(change)

  def mechanics(%__MODULE__{op: :sequence, arguments: rules}),
    do: %{op: :sequence, effects: Enum.map(rules, &mechanics/1)}

  def mechanics(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}),
    do: %{
      op: :conditional,
      condition: Condition.mechanics(condition),
      yes: mechanics(yes),
      no: mechanics(no)
    }

  def mechanics(%__MODULE__{op: :each_enemy, arguments: [selection, body]}),
    do: %{
      op: :each_enemy,
      selection: EnemySelection.mechanics(selection),
      body: mechanics(body),
      order: :actor_id,
      candidates: :living_on_entry,
      skip_defeated: true
    }

  def mechanics(%__MODULE__{op: :repeat, arguments: [count, body]}),
    do: %{op: :repeat, count: Quantity.mechanics(count), body: mechanics(body)}

  def mechanics(%__MODULE__{op: :snapshot, arguments: [quantity, body]}),
    do: %{op: :snapshot, quantity: Quantity.mechanics(quantity), body: mechanics(body)}

  def mechanics(%__MODULE__{
        op: :transfer_all,
        arguments: [owner, from, to, reason, filter, order_by]
      }),
      do: %{
        op: :transfer_all,
        order_by: order_by,
        owner: Target.mechanics(owner),
        from: from,
        to: to,
        reason: reason,
        timing: :simultaneous,
        filter: CardFilter.mechanics(filter)
      }

  def mechanics(%__MODULE__{op: :reaction_checkpoint}),
    do: %{op: :reaction_checkpoint, wait_for: :all_pending_reactions}

  def mechanics(%__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]}),
    do: %{
      op: :hits,
      kind: kind,
      source: Target.mechanics(source),
      targets: hit_target_mechanics(targets),
      amounts: Enum.map(amounts, &Quantity.mechanics/1),
      count: Quantity.mechanics(count)
    }

  defp execute(state, %VirtualAttack{op: :finish_virtual_attack} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %FinishScry{} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %CardCopy{op: :finish_card_copy} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %FinishCard{} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %CardAttachment{op: :release_card_attachment} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %SelectedHits{op: :finish_selected_hits} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %CardMove{reason: :expiry} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, %__MODULE__{op: :sequence} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, rule, trace, mode) do
    if mode.combat and State.outcome(state) != :ongoing,
      do: {state, trace},
      else: execute_rule(state, rule, trace, mode)
  end

  defp execute_rule(state, %__MODULE__{op: :reaction_checkpoint}, trace, _mode) do
    marker = %{op: :reaction_checkpoint, waiting: state.reactions.pending != []}

    if state.reactions.pending == [],
      do: {state, [marker | trace]},
      else: {:reactions, state, [marker | trace], []}
  end

  defp execute_rule(state, %Effect{target: %EnemySelection{}} = effect, trace, mode) do
    effect = %{effect | amount: Quantity.bind_counts(effect.amount, state, mode.catalog)}

    if mode.preview and Effect.selection_uncertain?(state, effect) do
      {:chance, state, trace, Effect.selection_chance(state, effect)}
    else
      {next, results} = Effect.resolve_selection(state, effect)
      {next, Enum.reverse(results, trace)}
    end
  end

  defp execute_rule(state, %DefeatBonus{} = rule, trace, mode) do
    {next, results} = DefeatBonus.resolve(state, rule, catalog: mode.catalog, combat: mode.combat)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %RunItemHandoff{} = rule, trace, _mode) do
    {next, result} = RunItemHandoff.suspend(state, rule)
    {:reactions, next, [result | trace], []}
  end

  defp execute_rule(state, %PotionReward{} = rule, trace, mode) do
    case PotionReward.resolve(state, rule, mode) do
      {:chance, blocked} -> {:chance, state, trace, blocked}
      {next, result} -> {next, [result | trace]}
    end
  end

  defp execute_rule(state, %DieAbilityCopy{} = rule, trace, mode),
    do: execute(state, DieAbilityCopy.expand(state, rule), trace, mode)

  defp execute_rule(state, %DrawAndPlay{} = rule, trace, mode) do
    case DrawAndPlay.expand(state, rule, mode) do
      {:chance, next, results, blocked} ->
        {:chance, next, Enum.reverse(results, trace), blocked}

      {next, results, body} ->
        execute(next, body, Enum.reverse(results, trace), mode)
    end
  end

  defp execute_rule(state, %DrawBranch{} = rule, trace, mode) do
    unless is_struct(mode.catalog, Catalog),
      do: raise(ArgumentError, "draw branches require catalog context")

    result =
      if mode.preview do
        Draw.preview_transition(state, DrawBranch.draw_effect(rule), catalog: mode.catalog)
      else
        {next, result} = Draw.resolve(state, DrawBranch.draw_effect(rule), catalog: mode.catalog)
        {next, [result]}
      end

    case result do
      {:chance, next, results, blocked} ->
        {:chance, next, Enum.reverse(results, trace),
         Map.put(DrawBranch.mechanics(rule), :pending_draw, blocked)}

      {next, results} ->
        {body, matched} = DrawBranch.branch(rule, results, mode.catalog, next)
        marker = %{op: :draw_branch_result, owner: rule.owner, matched: matched}
        execute(next, body, [marker | Enum.reverse(results, trace)], mode)
    end
  end

  defp execute_rule(state, %Effect{op: :draw} = effect, trace, %{preview: true} = mode) do
    effect = %{effect | amount: Quantity.bind_counts(effect.amount, state, mode.catalog)}

    case Draw.preview_transition(state, effect, catalog: mode.catalog) do
      {next, results} -> {next, Enum.reverse(results, trace)}
      {:chance, next, results, blocked} -> {:chance, next, Enum.reverse(results, trace), blocked}
    end
  end

  defp execute_rule(state, %Effect{} = effect, trace, mode) do
    effect = %{effect | amount: Quantity.bind_counts(effect.amount, state, mode.catalog)}

    if mode.preview and Resolver.uncertain?(state, effect) do
      {:chance, state, trace, Resolver.chance(effect)}
    else
      {state, consequence} = Resolver.resolve(state, effect, catalog: mode.catalog)
      {state, [consequence | trace]}
    end
  end

  defp execute_rule(state, %CardMove{} = move, trace, mode) do
    if mode.preview and CardMove.uncertain?(state, move) do
      {:chance, state, trace, CardMove.mechanics(move)}
    else
      {state, result} = CardMove.resolve(state, move, catalog: mode.catalog)
      {state, [result | trace]}
    end
  end

  defp execute_rule(state, %PowerChange{} = change, trace, _mode) do
    {state, result} = PowerChange.resolve(state, change)
    {state, [result | trace]}
  end

  defp execute_rule(state, %SelectedHits{op: :selected_hits} = rule, trace, mode),
    do: execute(state, SelectedHits.start(state, rule, mode.catalog), trace, mode)

  defp execute_rule(state, %SelectedHits{op: :selected_hit} = rule, trace, mode) do
    {next, results, continuation} =
      SelectedHits.step(state, rule, combat: mode.combat, catalog: mode.catalog)

    execute(next, continuation, Enum.reverse(results, trace), mode)
  end

  defp execute_rule(state, %SelectedHits{op: :finish_selected_hits} = rule, trace, _mode) do
    {next, results} = SelectedHits.finish(state, rule)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %Deferred{} = rule, trace, _mode) do
    {next, result} = Deferred.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %TimedPower{} = rule, trace, _mode) do
    {next, result} = TimedPower.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %VirtualAttack{op: :virtual_attack} = rule, trace, mode) do
    {next, body} = VirtualAttack.start(state, rule)
    execute(next, body, [%{op: :virtual_attack_started, owner: rule.owner} | trace], mode)
  end

  defp execute_rule(state, %Shivs{} = rule, trace, mode) do
    {next, body, marker} = Shivs.expand(state, rule, mode.catalog)
    execute(next, body, [marker | trace], mode)
  end

  defp execute_rule(state, %Poison{}, trace, _mode) do
    {next, results} = Poison.resolve(state)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %VirtualAttack{op: :finish_virtual_attack} = rule, trace, _mode) do
    {next, result} = VirtualAttack.complete(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %CardCopy{op: :finish_card_copy} = rule, trace, mode) do
    {next, result} = CardCopy.complete(state, rule, mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %CardAttachment{} = rule, trace, _mode) do
    {next, result} = CardAttachment.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %EnemyEscape{} = rule, trace, _mode) do
    {next, results} = EnemyEscape.resolve(state, rule)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %Summon{} = rule, trace, mode) do
    count = Summon.pending_count(state, rule)

    cond do
      mode.preview and Summon.uncertain?(rule, count) ->
        {:chance, state, trace, Summon.mechanics(rule)}

      true ->
        {next, setup, result} = Summon.resolve(state, rule, count)
        execute(next, setup, [result | trace], mode)
    end
  end

  defp execute_rule(state, %CardSupply{} = rule, trace, mode) do
    {next, result} = CardSupply.resolve(state, rule, mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %CardHistory{} = rule, trace, _mode),
    do: {CardHistory.enter(state, rule), [%{op: :card_body_started, card: rule.card} | trace]}

  defp execute_rule(state, %HistoryCopy{} = rule, trace, mode) do
    {next, body, prefix} = HistoryCopy.expand(state, rule, mode.catalog)
    execute(next, body, Enum.reverse(prefix, trace), mode)
  end

  defp execute_rule(state, %CardReplay{} = rule, trace, mode) do
    {next, body, prefix} = CardReplay.expand(state, rule, mode.catalog)
    execute(next, body, Enum.reverse(prefix, trace), mode)
  end

  defp execute_rule(state, %CardCopy{} = rule, trace, mode) do
    if mode.preview and CardCopy.uncertain?(state, rule) do
      {:chance, state, trace, Map.put(CardCopy.mechanics(rule), :unknown_source, true)}
    else
      {next, body, prefix} = CardCopy.expand(state, rule, mode.catalog)
      execute(next, body, Enum.reverse(prefix, trace), mode)
    end
  end

  defp execute_rule(state, %Autoplay{} = rule, trace, mode) do
    if mode.preview and Autoplay.uncertain?(state, rule) do
      {:chance, state, trace, Map.put(Autoplay.mechanics(rule), :unknown_source, true)}
    else
      {next, body, markers} = Autoplay.expand(state, rule, mode.catalog)
      execute(next, body, Enum.reverse(markers, trace), mode)
    end
  end

  defp execute_rule(state, %FinishScry{} = rule, trace, _mode) do
    {next, results} = FinishScry.resolve(state, rule)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %FinishCard{} = rule, trace, mode) do
    {next, result} = FinishCard.resolve(state, rule, mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %Scry{} = rule, trace, mode) do
    if mode.preview and Scry.uncertain?(state, rule) do
      {:chance, state, trace, Scry.mechanics(rule)}
    else
      {next, result} = Choices.suspend(state, rule, mode.catalog)
      {next, [result | trace]}
    end
  end

  defp execute_rule(state, %CardCostGrant{} = rule, trace, mode) do
    {next, result} = CardCostGrant.resolve(state, rule, catalog: mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %CardRetention{} = rule, trace, _mode) do
    {next, result} = CardRetention.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %DrawControl{} = rule, trace, _mode) do
    {next, result} = DrawControl.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %Shuffle{} = rule, trace, mode) do
    if mode.preview and Shuffle.uncertain?(state, rule) do
      {:chance, state, trace, Shuffle.mechanics(rule)}
    else
      {next, result} = Shuffle.resolve(state, rule)
      {next, [result | trace]}
    end
  end

  defp execute_rule(state, %HpLossGuard{} = rule, trace, mode) do
    {next, result} = HpLossGuard.install(state, rule, mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %CardEconomy{} = rule, trace, mode),
    do: execute(state, CardEconomy.expand(state, rule, mode.catalog), trace, mode)

  defp execute_rule(state, %Orbs{} = rule, trace, mode) do
    {next, results, body} = Orbs.resolve(state, rule, mode.catalog)
    execute(next, body, Enum.reverse(results, trace), mode)
  end

  defp execute_rule(state, %StanceChange{} = rule, trace, _mode) do
    {next, results} = StanceChange.resolve(state, rule)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %ChooseCards{} = choice, trace, mode) do
    if mode.preview and ChooseCards.uncertain?(state, choice) do
      {:chance, state, trace, Map.put(ChooseCards.mechanics(choice), :unknown_contents, true)}
    else
      {state, result} = Choices.suspend(state, choice, mode.catalog)

      if state.pending_choice do
        {state, [result | trace]}
      else
        execute(
          state,
          bind_context(choice.after_selection, %{selection_count: 0}),
          [result | trace],
          mode
        )
      end
    end
  end

  defp execute_rule(state, %ChooseOption{} = rule, trace, mode) do
    {next, result} = Choices.suspend(state, rule, mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %ChoosePlayer{all: true} = rule, trace, mode) do
    bodies =
      for owner <- ChoosePlayer.candidates(state, rule),
          do: bind_targets(rule.body, %{chosen_player: owner})

    execute_sequence(state, bodies, trace, mode)
  end

  defp execute_rule(state, %ChoosePlayer{} = rule, trace, mode) do
    case {rule.auto_single, ChoosePlayer.candidates(state, rule)} do
      {true, [target]} ->
        body = bind_targets(rule.body, %{chosen_player: target})
        marker = %{op: :player_chosen, owner: rule.owner, target: target, automatic: true}
        execute(state, body, [marker | trace], mode)

      _ ->
        {next, result} = Choices.suspend(state, rule, mode.catalog)
        {next, [result | trace]}
    end
  end

  defp execute_rule(state, %ChooseEnemy{} = choice, trace, mode) do
    {next, result} = Choices.suspend(state, choice, mode.catalog)

    if is_nil(next.pending_choice),
      do: execute(next, choice.if_none, [result | trace], mode),
      else: {next, [result | trace]}
  end

  defp execute_rule(state, %__MODULE__{op: :sequence, arguments: rules}, trace, mode) do
    execute_sequence(state, rules, trace, mode)
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter, order_by]} =
           rule,
         trace,
         mode
       ) do
    if filter != CardFilter.all([]) and not is_struct(mode.catalog, Catalog),
      do: raise(ArgumentError, "filtered bulk transfers require catalog context")

    zones = State.zones!(state, owner)

    if mode.preview and from == :draw and Enum.any?(zones.draw, &(&1 not in zones.known_top)) do
      {:chance, state, trace, Map.put(mechanics(rule), :unknown_source, true)}
    else
      moves =
        state
        |> State.zones!(owner)
        |> Map.fetch!(from)
        |> then(fn copies -> if from == :draw, do: Enum.reverse(copies), else: copies end)
        |> Enum.filter(fn copy ->
          filter == CardFilter.all([]) or
            CardFilter.evaluate(filter, Catalog.card!(mode.catalog, state, copy))
        end)
        |> then(fn copies ->
          if order_by == :energy_desc do
            unless is_struct(mode.catalog, Catalog),
              do: raise(ArgumentError, "ordered transfers require a catalog")

            CardCost.order_copies(copies, state, mode.catalog, owner)
          else
            copies
          end
        end)
        |> Enum.map(&CardMove.new(owner, &1, from, to, reason))

      {next, results} = CardMove.resolve_batch(state, moves, catalog: mode.catalog)
      {next, Enum.reverse(results, trace)}
    end
  end

  defp execute_rule(state, %__MODULE__{op: :snapshot, arguments: [quantity, body]}, trace, mode) do
    saved = Quantity.literal(quantity.unit, Quantity.evaluate(quantity, state, mode.catalog))
    execute(state, bind_context(body, %{saved_quantity: saved}), trace, mode)
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :conditional, arguments: [condition, yes, no]},
         trace,
         mode
       ) do
    execute(
      state,
      if(Condition.evaluate(condition, state, mode.catalog), do: yes, else: no),
      trace,
      mode
    )
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :each_enemy, arguments: [selection, body]},
         trace,
         mode
       ) do
    rules =
      for id <- EnemySelection.resolve(state, selection) do
        alive = Condition.compare(:gt, Quantity.resource(id, :hp), Quantity.literal(:hp, 0))
        conditional(alive, bind_targets(body, %{chosen_enemy: id}))
      end

    execute_sequence(state, rules, trace, mode)
  end

  defp execute_rule(state, %__MODULE__{op: :repeat, arguments: [count, body]}, trace, mode) do
    case Quantity.evaluate(count, state, mode.catalog) do
      0 ->
        {state, trace}

      count when is_integer(count) and count > 0 ->
        execute_sequence(state, List.duplicate(body, count), trace, mode)
    end
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]},
         trace,
         mode
       ) do
    {state, hit_trace} =
      Hits.resolve(state, source, targets, amounts, count,
        combat: mode.combat,
        kind: kind,
        catalog: mode.catalog
      )

    {state, Enum.reverse(hit_trace, trace)}
  end

  defp execute_sequence(state, [], trace, _mode), do: {state, trace}

  defp execute_sequence(state, [rule | rest], trace, mode) do
    case execute(state, rule, trace, mode) do
      {:reactions, next, results, continuation} ->
        {:reactions, next, results, continuation ++ rest}

      {:chance, _, _, _} = boundary ->
        boundary

      {%State{pending_choice: nil} = next, results} ->
        execute_sequence(next, rest, results, mode)

      {next, results} ->
        pending = next.pending_choice

        {%{next | pending_choice: %{pending | continuation: pending.continuation ++ rest}},
         results}
    end
  end

  defp rule!(%Effect{}), do: :ok
  defp rule!(%HpLossGuard{}), do: :ok
  defp rule!(%CardEconomy{}), do: :ok
  defp rule!(%Orbs{}), do: :ok
  defp rule!(%StanceChange{}), do: :ok
  defp rule!(%Deferred{}), do: :ok
  defp rule!(%SelectedHits{}), do: :ok
  defp rule!(%DefeatBonus{}), do: :ok
  defp rule!(%DrawBranch{}), do: :ok
  defp rule!(%DrawAndPlay{}), do: :ok
  defp rule!(%DieAbilityCopy{}), do: :ok
  defp rule!(%PotionReward{}), do: :ok
  defp rule!(%RunItemHandoff{}), do: :ok
  defp rule!(%TimedPower{}), do: :ok
  defp rule!(%VirtualAttack{}), do: :ok
  defp rule!(%Shivs{}), do: :ok
  defp rule!(%Poison{}), do: :ok
  defp rule!(%CardCopy{}), do: :ok
  defp rule!(%EnemyEscape{}), do: :ok
  defp rule!(%Summon{}), do: :ok
  defp rule!(%CardSupply{}), do: :ok
  defp rule!(%CardHistory{}), do: :ok
  defp rule!(%HistoryCopy{}), do: :ok
  defp rule!(%CardAttachment{}), do: :ok
  defp rule!(%CardReplay{}), do: :ok
  defp rule!(%Autoplay{}), do: :ok
  defp rule!(%FinishScry{}), do: :ok
  defp rule!(%FinishCard{}), do: :ok
  defp rule!(%Scry{}), do: :ok
  defp rule!(%CardCostGrant{}), do: :ok
  defp rule!(%CardRetention{}), do: :ok
  defp rule!(%DrawControl{}), do: :ok
  defp rule!(%Shuffle{}), do: :ok
  defp rule!(%CardMove{}), do: :ok
  defp rule!(%PowerChange{}), do: :ok
  defp rule!(%ChooseCards{}), do: :ok
  defp rule!(%ChooseOption{}), do: :ok
  defp rule!(%ChoosePlayer{}), do: :ok
  defp rule!(%ChooseEnemy{}), do: :ok
  defp rule!(%__MODULE__{}), do: :ok
  defp rule!(_), do: raise(ArgumentError, "expected a typed effect or program")

  defp bind_hit_targets(%EnemySelection{} = selection, bindings),
    do: EnemySelection.bind_targets(selection, bindings)

  defp bind_hit_targets(targets, bindings), do: Enum.map(targets, &Target.bind(&1, bindings))

  defp hit_target_mechanics(%EnemySelection{} = selection),
    do: EnemySelection.mechanics(selection)

  defp hit_target_mechanics(targets), do: Enum.map(targets, &Target.mechanics/1)
end
