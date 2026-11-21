defmodule Spire.Program do
  @moduledoc """
  Composes resource effects without introducing a new operation for every combination.
  This is the rule interpreter, not yet the combat phase or legal-action engine.
  """
  alias Spire.{
    Autoplay,
    VirtualAttack,
    Shivs,
    Poison,
    FinishCard,
    FinishScry,
    CardFilter,
    Catalog,
    CardMove,
    CardRetention,
    ChooseCards,
    ChooseEnemy,
    Choices,
    Draw,
    DrawControl,
    Deferred,
    Condition,
    Effect,
    EnemyEffect,
    EnemySelection,
    Hits,
    PowerChange,
    Quantity,
    Resolver,
    State,
    Scry,
    StanceChange,
    Target
  }

  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]

  @type rule ::
          VirtualAttack.t()
          | Shivs.t()
          | Poison.t()
          | Autoplay.t()
          | FinishCard.t()
          | FinishScry.t()
          | Effect.t()
          | EnemyEffect.t()
          | CardMove.t()
          | CardRetention.t()
          | Scry.t()
          | PowerChange.t()
          | ChooseCards.t()
          | ChooseEnemy.t()
          | Deferred.t()
          | DrawControl.t()
          | StanceChange.t()
          | t()
  @type t :: %__MODULE__{op: atom(), arguments: list()}

  def sequence(rules) when is_list(rules) do
    Enum.each(rules, &rule!/1)
    %__MODULE__{op: :sequence, arguments: rules}
  end

  def conditional(%Condition{} = condition, yes, no \\ sequence([])) do
    rule!(yes)
    rule!(no)
    %__MODULE__{op: :conditional, arguments: [condition, yes, no]}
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

  @doc "Captures the number of matching physical copies in a public zone as saved(:count)."
  def snapshot_card_count(owner, zone, %CardFilter{} = filter, body) do
    unless Target.valid?(owner) and zone in [:hand, :discard, :exhaust, :playing, :powers, :scry],
      do: raise(ArgumentError, "card counts require a valid owner and public zone")

    rule!(body)
    %__MODULE__{op: :snapshot_card_count, arguments: [owner, zone, filter, body]}
  end

  @doc "Automatically transfers every copy in a public zone as one simultaneous batch."
  def transfer_all(owner, from, to, reason \\ :effect, options \\ []) do
    unless from in [:hand, :discard, :exhaust] and to in [:discard, :exhaust] and from != to,
      do:
        raise(
          ArgumentError,
          "bulk transfers require distinct public source and discard/exhaust destination"
        )

    _ = CardMove.new(owner, Spire.CardRef.relative(:chosen), from, to, reason)
    filter = Keyword.get(options, :filter, CardFilter.all([]))
    unless is_struct(filter, CardFilter), do: raise(ArgumentError, "invalid bulk-transfer filter")
    %__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter]}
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

    {state, reverse_trace} = execute(state, rule, [], mode)
    {state, Enum.reverse(reverse_trace)}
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

    case execute(state, rule, [], mode) do
      {next, trace} -> {next, Enum.reverse(trace)}
      {:chance, next, trace, effect} -> {:chance, next, Enum.reverse(trace), effect}
    end
  end

  def bind_targets(%Effect{} = effect, bindings), do: Effect.bind_targets(effect, bindings)

  def bind_targets(%EnemyEffect{} = effect, bindings),
    do: EnemyEffect.bind_targets(effect, bindings)

  def bind_targets(%StanceChange{} = rule, bindings),
    do: StanceChange.bind_targets(rule, bindings)

  def bind_targets(%VirtualAttack{} = rule, bindings),
    do: VirtualAttack.bind_targets(rule, bindings)

  def bind_targets(%Shivs{} = rule, bindings), do: Shivs.bind_targets(rule, bindings)
  def bind_targets(%Poison{} = rule, _bindings), do: rule

  def bind_targets(%Autoplay{} = rule, bindings), do: Autoplay.bind_targets(rule, bindings)
  def bind_targets(%FinishScry{} = rule, bindings), do: FinishScry.bind_targets(rule, bindings)
  def bind_targets(%FinishCard{} = rule, bindings), do: FinishCard.bind_targets(rule, bindings)

  def bind_targets(%Scry{} = rule, bindings), do: Scry.bind_targets(rule, bindings)

  def bind_targets(%CardRetention{} = rule, bindings),
    do: CardRetention.bind_targets(rule, bindings)

  def bind_targets(%DrawControl{} = rule, bindings), do: DrawControl.bind_targets(rule, bindings)
  def bind_targets(%Deferred{} = rule, bindings), do: Deferred.bind_targets(rule, bindings)
  def bind_targets(%CardMove{} = move, bindings), do: CardMove.bind_targets(move, bindings)

  def bind_targets(%ChooseCards{} = choice, bindings),
    do: ChooseCards.bind_targets(choice, bindings)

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

  def bind_targets(%__MODULE__{op: :repeat, arguments: [count, body]}, bindings),
    do: repeat(Quantity.bind_targets(count, bindings), bind_targets(body, bindings))

  def bind_targets(%__MODULE__{op: :snapshot, arguments: [quantity, body]}, bindings),
    do: snapshot(Quantity.bind_targets(quantity, bindings), bind_targets(body, bindings))

  def bind_targets(
        %__MODULE__{op: :snapshot_card_count, arguments: [owner, zone, filter, body]},
        bindings
      ),
      do:
        snapshot_card_count(
          Target.bind(owner, bindings),
          zone,
          filter,
          bind_targets(body, bindings)
        )

  def bind_targets(
        %__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter]},
        bindings
      ),
      do: transfer_all(Target.bind(owner, bindings), from, to, reason, filter: filter)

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

  def bind(%Effect{} = effect, amount),
    do: %{effect | amount: Quantity.bind(effect.amount, amount)}

  def bind(%EnemyEffect{} = effect, amount), do: EnemyEffect.bind(effect, amount)

  def bind(%Deferred{} = rule, amount), do: Deferred.bind(rule, amount)
  def bind(%VirtualAttack{} = rule, amount), do: VirtualAttack.bind(rule, amount)
  def bind(%Shivs{} = rule, amount), do: Shivs.bind(rule, amount)
  def bind(%Poison{} = rule, _amount), do: rule
  def bind(%Autoplay{} = rule, amount), do: Autoplay.bind(rule, amount)
  def bind(%FinishScry{} = rule, _amount), do: rule
  def bind(%FinishCard{} = rule, _amount), do: rule

  def bind(%Scry{} = rule, amount), do: Scry.bind(rule, amount)

  def bind(%CardRetention{} = rule, _amount), do: rule

  def bind(%DrawControl{} = rule, _amount), do: rule
  def bind(%StanceChange{} = rule, _amount), do: rule

  def bind(%CardMove{} = move, _amount), do: move
  def bind(%ChooseCards{} = choice, amount), do: ChooseCards.bind(choice, amount)
  def bind(%ChooseEnemy{} = choice, amount), do: ChooseEnemy.bind(choice, amount)

  def bind(%PowerChange{} = change, amount),
    do: %{change | amount: Quantity.bind(change.amount, amount)}

  def bind(%__MODULE__{op: :sequence, arguments: rules}, amount),
    do: sequence(Enum.map(rules, &bind(&1, amount)))

  def bind(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}, amount),
    do: conditional(Condition.bind(condition, amount), bind(yes, amount), bind(no, amount))

  def bind(%__MODULE__{op: :repeat, arguments: [count, body]}, amount),
    do: repeat(Quantity.bind(count, amount), bind(body, amount))

  def bind(%__MODULE__{op: :snapshot, arguments: [quantity, body]}, amount),
    do: snapshot(Quantity.bind(quantity, amount), bind(body, amount))

  def bind(%__MODULE__{op: :snapshot_card_count, arguments: [owner, zone, filter, body]}, amount),
    do: snapshot_card_count(owner, zone, filter, bind(body, amount))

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

  def bind_play(%Effect{} = effect, context),
    do: %{effect | amount: Quantity.bind_play(effect.amount, context)}

  def bind_play(%EnemyEffect{} = effect, context), do: EnemyEffect.bind_context(effect, context)

  def bind_play(%Deferred{} = rule, context), do: Deferred.bind_context(rule, context)
  def bind_play(%VirtualAttack{} = rule, context), do: VirtualAttack.bind_context(rule, context)
  def bind_play(%Shivs{} = rule, context), do: Shivs.bind_context(rule, context)
  def bind_play(%Poison{} = rule, _context), do: rule
  def bind_play(%Autoplay{} = rule, context), do: Autoplay.bind_context(rule, context)
  def bind_play(%FinishScry{} = rule, _context), do: rule
  def bind_play(%FinishCard{} = rule, _context), do: rule

  def bind_play(%Scry{} = rule, context), do: Scry.bind_context(rule, context)

  def bind_play(%CardRetention{} = rule, _context), do: rule

  def bind_play(%DrawControl{} = rule, _context), do: rule
  def bind_play(%StanceChange{} = rule, _context), do: rule

  def bind_play(%PowerChange{} = change, context),
    do: %{change | amount: Quantity.bind_context(change.amount, context)}

  def bind_play(%CardMove{} = move, _context), do: move
  def bind_play(%ChooseCards{} = choice, context), do: ChooseCards.bind_context(choice, context)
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
        %__MODULE__{op: :snapshot_card_count, arguments: [owner, zone, filter, body]},
        context
      ),
      do:
        snapshot_card_count(
          owner,
          zone,
          filter,
          bind_play(body, Map.delete(context, :saved_quantity))
        )

  def bind_play(
        %__MODULE__{op: :hits, arguments: [source, targets, amounts, count, kind]},
        context
      ),
      do:
        hits(
          source,
          targets,
          Enum.map(amounts, &Quantity.bind_play(&1, context)),
          Quantity.bind_play(count, context),
          kind: kind
        )

  def mechanics(%Effect{} = effect), do: Effect.mechanics(effect)
  def mechanics(%EnemyEffect{} = effect), do: EnemyEffect.mechanics(effect)
  def mechanics(%StanceChange{} = rule), do: StanceChange.mechanics(rule)
  def mechanics(%Deferred{} = rule), do: Deferred.mechanics(rule)
  def mechanics(%VirtualAttack{} = rule), do: VirtualAttack.mechanics(rule)
  def mechanics(%Shivs{} = rule), do: Shivs.mechanics(rule)
  def mechanics(%Poison{} = rule), do: Poison.mechanics(rule)
  def mechanics(%Autoplay{} = rule), do: Autoplay.mechanics(rule)
  def mechanics(%FinishScry{} = rule), do: FinishScry.mechanics(rule)
  def mechanics(%FinishCard{} = rule), do: FinishCard.mechanics(rule)

  def mechanics(%Scry{} = rule), do: Scry.mechanics(rule)

  def mechanics(%CardRetention{} = rule), do: CardRetention.mechanics(rule)

  def mechanics(%DrawControl{} = rule), do: DrawControl.mechanics(rule)
  def mechanics(%CardMove{} = move), do: CardMove.mechanics(move)
  def mechanics(%ChooseCards{} = choice), do: ChooseCards.mechanics(choice)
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

  def mechanics(%__MODULE__{op: :repeat, arguments: [count, body]}),
    do: %{op: :repeat, count: Quantity.mechanics(count), body: mechanics(body)}

  def mechanics(%__MODULE__{op: :snapshot, arguments: [quantity, body]}),
    do: %{op: :snapshot, quantity: Quantity.mechanics(quantity), body: mechanics(body)}

  def mechanics(%__MODULE__{op: :snapshot_card_count, arguments: [owner, zone, filter, body]}),
    do: %{
      op: :snapshot_card_count,
      owner: Target.mechanics(owner),
      zone: zone,
      filter: CardFilter.mechanics(filter),
      body: mechanics(body)
    }

  def mechanics(%__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter]}),
    do: %{
      op: :transfer_all,
      owner: Target.mechanics(owner),
      from: from,
      to: to,
      reason: reason,
      timing: :simultaneous,
      filter: CardFilter.mechanics(filter)
    }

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

  defp execute(state, %FinishCard{} = rule, trace, mode),
    do: execute_rule(state, rule, trace, mode)

  defp execute(state, rule, trace, mode) do
    if mode.combat and State.outcome(state) != :ongoing,
      do: {state, trace},
      else: execute_rule(state, rule, trace, mode)
  end

  defp execute_rule(state, %Effect{op: :draw} = effect, trace, %{preview: true}) do
    case Draw.preview_transition(state, effect) do
      {next, results} -> {next, Enum.reverse(results, trace)}
      {:chance, next, results, blocked} -> {:chance, next, Enum.reverse(results, trace), blocked}
    end
  end

  defp execute_rule(state, %Effect{} = effect, trace, mode) do
    if mode.preview and Resolver.uncertain?(state, effect) do
      {:chance, state, trace, Resolver.chance(effect)}
    else
      {state, consequence} = Resolver.resolve(state, effect)
      {state, [consequence | trace]}
    end
  end

  defp execute_rule(state, %EnemyEffect{} = effect, trace, mode) do
    if mode.preview and EnemyEffect.uncertain?(state, effect) do
      {:chance, state, trace, EnemyEffect.chance(state, effect)}
    else
      {next, results} = EnemyEffect.resolve(state, effect)
      {next, Enum.reverse(results, trace)}
    end
  end

  defp execute_rule(state, %CardMove{} = move, trace, mode) do
    if mode.preview and CardMove.uncertain?(state, move) do
      {:chance, state, trace, CardMove.mechanics(move)}
    else
      {state, result} = CardMove.resolve(state, move)
      {state, [result | trace]}
    end
  end

  defp execute_rule(state, %PowerChange{} = change, trace, _mode) do
    {state, result} = PowerChange.resolve(state, change)
    {state, [result | trace]}
  end

  defp execute_rule(state, %Deferred{} = rule, trace, _mode) do
    {next, result} = Deferred.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %VirtualAttack{op: :virtual_attack} = rule, trace, mode),
    do:
      execute(
        state,
        VirtualAttack.expand(rule),
        [%{op: :virtual_attack_started, owner: rule.owner} | trace],
        mode
      )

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

  defp execute_rule(state, %Autoplay{} = rule, trace, mode) do
    {next, body, markers} = Autoplay.expand(state, rule, mode.catalog)
    execute(next, body, Enum.reverse(markers, trace), mode)
  end

  defp execute_rule(state, %FinishScry{} = rule, trace, _mode) do
    {next, results} = FinishScry.resolve(state, rule)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %FinishCard{} = rule, trace, _mode) do
    {next, result} = FinishCard.resolve(state, rule)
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

  defp execute_rule(state, %CardRetention{} = rule, trace, _mode) do
    {next, result} = CardRetention.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %DrawControl{} = rule, trace, _mode) do
    {next, result} = DrawControl.resolve(state, rule)
    {next, [result | trace]}
  end

  defp execute_rule(state, %StanceChange{} = rule, trace, _mode) do
    {next, results} = StanceChange.resolve(state, rule)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %ChooseCards{} = choice, trace, mode) do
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

  defp execute_rule(state, %ChooseEnemy{} = choice, trace, mode) do
    {next, result} = Choices.suspend(state, choice, mode.catalog)
    {next, [result | trace]}
  end

  defp execute_rule(state, %__MODULE__{op: :sequence, arguments: rules}, trace, mode) do
    execute_sequence(state, rules, trace, mode)
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :transfer_all, arguments: [owner, from, to, reason, filter]},
         trace,
         mode
       ) do
    if filter != CardFilter.all([]) and not is_struct(mode.catalog, Catalog),
      do: raise(ArgumentError, "filtered bulk transfers require catalog context")

    moves =
      state
      |> State.zones!(owner)
      |> Map.fetch!(from)
      |> Enum.filter(fn copy ->
        filter == CardFilter.all([]) or
          CardFilter.evaluate(filter, Catalog.card!(mode.catalog, copy))
      end)
      |> Enum.map(&CardMove.new(owner, &1, from, to, reason))

    {next, results} = CardMove.resolve_batch(state, moves)
    {next, Enum.reverse(results, trace)}
  end

  defp execute_rule(state, %__MODULE__{op: :snapshot, arguments: [quantity, body]}, trace, mode) do
    saved = Quantity.literal(quantity.unit, Quantity.evaluate(quantity, state))
    execute(state, bind_context(body, %{saved_quantity: saved}), trace, mode)
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :snapshot_card_count, arguments: [owner, zone, filter, body]},
         trace,
         mode
       ) do
    if filter != CardFilter.all([]) and not is_struct(mode.catalog, Catalog),
      do: raise(ArgumentError, "filtered card counts require catalog context")

    count =
      state
      |> State.zones!(owner)
      |> Map.fetch!(zone)
      |> Enum.count(fn copy ->
        filter == CardFilter.all([]) or
          CardFilter.evaluate(filter, Catalog.card!(mode.catalog, copy))
      end)

    execute(
      state,
      bind_context(body, %{saved_quantity: Quantity.literal(:count, count)}),
      trace,
      mode
    )
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :conditional, arguments: [condition, yes, no]},
         trace,
         mode
       ) do
    execute(state, if(Condition.evaluate(condition, state), do: yes, else: no), trace, mode)
  end

  defp execute_rule(state, %__MODULE__{op: :repeat, arguments: [count, body]}, trace, mode) do
    case Quantity.evaluate(count, state) do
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
      Hits.resolve(state, source, targets, amounts, count, combat: mode.combat, kind: kind)

    {state, Enum.reverse(hit_trace, trace)}
  end

  defp execute_sequence(state, [], trace, _mode), do: {state, trace}

  defp execute_sequence(state, [rule | rest], trace, mode) do
    case execute(state, rule, trace, mode) do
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
  defp rule!(%EnemyEffect{}), do: :ok
  defp rule!(%StanceChange{}), do: :ok
  defp rule!(%Deferred{}), do: :ok
  defp rule!(%VirtualAttack{}), do: :ok
  defp rule!(%Shivs{}), do: :ok
  defp rule!(%Poison{}), do: :ok
  defp rule!(%Autoplay{}), do: :ok
  defp rule!(%FinishScry{}), do: :ok
  defp rule!(%FinishCard{}), do: :ok
  defp rule!(%Scry{}), do: :ok
  defp rule!(%CardRetention{}), do: :ok
  defp rule!(%DrawControl{}), do: :ok
  defp rule!(%CardMove{}), do: :ok
  defp rule!(%PowerChange{}), do: :ok
  defp rule!(%ChooseCards{}), do: :ok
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
