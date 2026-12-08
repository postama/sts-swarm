defmodule Spire.Choices do
  @moduledoc "Explicit choice suspension and resumption, independent of card names."
  alias Spire.{
    CardFilter,
    CardCost,
    CardMove,
    CardPlay,
    Catalog,
    ChooseCards,
    ChooseEnemy,
    ChoosePlayer,
    ChooseOption,
    PendingChoice,
    Program,
    Quantity,
    Scry,
    Shivs,
    State
  }

  def suspend(state, spec, catalog \\ nil)

  def suspend(%State{pending_choice: nil} = state, %Scry{} = spec, catalog),
    do: Scry.suspend(state, spec, catalog)

  def suspend(%State{pending_choice: nil} = state, %ChooseCards{} = spec, catalog) do
    if spec.order_by == :energy_desc and not is_struct(catalog, Catalog),
      do: raise(ArgumentError, "energy-ordered choices require catalog context")

    state =
      if spec.zone == :draw do
        zones = State.zones!(state, spec.owner)
        State.put_zones(state, spec.owner, %{zones | known_draw: Enum.sort(zones.draw)})
      else
        state
      end

    candidates = candidates(state, spec, catalog)
    minimum = Quantity.evaluate(spec.minimum, state, catalog)
    maximum = Quantity.evaluate(spec.maximum, state, catalog)
    unless minimum <= maximum, do: raise(ArgumentError, "choice minimum exceeds maximum")
    maximum = min(maximum, length(candidates))
    minimum = min(minimum, maximum)

    if maximum == 0 do
      {state, %{op: :choice_skipped, owner: spec.owner, zone: spec.zone}}
    else
      pending = %PendingChoice{
        spec: spec,
        minimum: minimum,
        maximum: maximum,
        candidates: candidates,
        catalog: catalog
      }

      {%{state | pending_choice: pending},
       %{
         op: :choice_requested,
         owner: spec.owner,
         zone: spec.zone,
         minimum: minimum,
         maximum: maximum,
         candidates: candidates
       }}
    end
  end

  def suspend(%State{pending_choice: nil} = state, %ChoosePlayer{} = spec, catalog) do
    candidates = ChoosePlayer.candidates(state, spec)
    unless candidates != [], do: raise(ArgumentError, "player choice needs a living recipient")

    pending = %PendingChoice{
      spec: spec,
      candidates: candidates,
      minimum: 1,
      maximum: 1,
      catalog: catalog
    }

    {%{state | pending_choice: pending},
     %{op: :player_choice_requested, owner: spec.owner, candidates: candidates}}
  end

  def suspend(%State{pending_choice: nil} = state, %ChooseEnemy{} = spec, catalog) do
    candidates = ChooseEnemy.candidates(state, spec)

    if candidates == [] do
      {state, %{op: :choice_skipped, owner: spec.owner, scope: spec.scope}}
    else
      pending = %PendingChoice{
        spec: spec,
        candidates: candidates,
        minimum: if(spec.optional, do: 0, else: 1),
        maximum: 1,
        catalog: catalog
      }

      {%{state | pending_choice: pending},
       %{
         op: :enemy_choice_requested,
         owner: spec.owner,
         scope: spec.scope,
         candidates: candidates
       }}
    end
  end

  def suspend(%State{pending_choice: nil} = state, %ChooseOption{} = spec, catalog) do
    unless State.actor!(state, spec.owner).role == :player,
      do: raise(ArgumentError, "option chooser must be a player")

    candidates = ChooseOption.candidates(spec)

    pending = %PendingChoice{
      spec: spec,
      candidates: candidates,
      minimum: 1,
      maximum: 1,
      catalog: catalog
    }

    {%{state | pending_choice: pending},
     %{op: :option_choice_requested, owner: spec.owner, candidates: candidates}}
  end

  def available(%State{pending_choice: nil}), do: []

  def available(%State{
        pending_choice: %{spec: %ChooseEnemy{optional: true}, candidates: candidates}
      }),
      do: [[] | Enum.map(candidates, &[&1])]

  def available(%State{pending_choice: %{spec: %ChooseEnemy{}, candidates: candidates}}),
    do: candidates

  def available(%State{pending_choice: %{spec: %ChoosePlayer{}, candidates: candidates}}),
    do: candidates

  def available(%State{pending_choice: %{spec: %ChooseOption{}, candidates: candidates}}),
    do: candidates

  def available(%State{pending_choice: pending}),
    do: Enum.flat_map(pending.minimum..pending.maximum, &combinations(pending.candidates, &1))

  defp combinations(_cards, 0), do: [[]]
  defp combinations([], _count), do: []

  defp combinations([first | rest], count),
    do: Enum.map(combinations(rest, count - 1), &[first | &1]) ++ combinations(rest, count)

  def action_tag(%State{pending_choice: %{spec: %ChooseOption{}}}), do: :choose_option

  def action_tag(%State{pending_choice: %{spec: %ChoosePlayer{}}}), do: :choose_player

  def action_tag(%State{pending_choice: %{spec: %ChooseEnemy{}}}), do: :choose_enemy
  def action_tag(%State{pending_choice: %{spec: %ChooseCards{}}}), do: :choose_cards
  def action_tag(%State{pending_choice: %{spec: %Scry{}}}), do: :choose_scry_discards

  def action_tag(%State{pending_choice: %{spec: %Shivs{op: :shiv_overflow}}}),
    do: :choose_shiv_overflow

  def resolve(%State{} = state, selected, options \\ []),
    do: Program.after_result(resume(state, selected, options, :execute), options)

  def preview_transition(%State{} = state, selected, options \\ []),
    do:
      Program.after_result(
        resume(state, selected, options, :preview),
        Keyword.put(options, :preview, true)
      )

  def preview(state, selected, options \\ []) do
    case preview_transition(state, selected, options) do
      {next, trace} ->
        result(next, trace)

      {:chance, next, trace, effect} ->
        %{
          status: :requires_chance,
          observation: State.observe(next),
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  def result(state, trace) do
    base = %{observation: State.observe(state), trace: trace}
    if state.pending_choice, do: Map.put(base, :status, :requires_choice), else: base
  end

  defp resume(
         %State{pending_choice: %{spec: %Shivs{op: :shiv_overflow}}} = state,
         selected,
         options,
         mode
       ) do
    _ = validate_state!(state)
    unless selected in available(state), do: raise(ArgumentError, "illegal Shiv overflow choice")
    pending = state.pending_choice
    options = Keyword.put(options, :catalog, pending.catalog || Keyword.get(options, :catalog))
    body = Program.sequence(Shivs.after_selection(pending.spec, selected) ++ pending.continuation)
    cleared = %{state | pending_choice: nil}

    result =
      if mode == :execute,
        do: Program.run(cleared, body, options),
        else: Program.preview_transition(cleared, body, options)

    marker = %{op: :shiv_overflow_chosen, owner: pending.spec.owner, targets: selected}

    case result do
      {next, trace} ->
        {next, cleanup} = complete(next, pending)
        {next, [marker | trace] ++ cleanup}

      {:chance, next, trace, effect} ->
        {:chance, next, [marker | trace], effect}
    end
  end

  defp resume(%State{pending_choice: %{spec: %Scry{}}} = state, selected, options, mode) do
    _ = validate_state!(state)
    unless selected in available(state), do: raise(ArgumentError, "illegal Scry selection")
    pending = state.pending_choice
    options = Keyword.put(options, :catalog, pending.catalog || Keyword.get(options, :catalog))

    {cleared, inline, prefix} =
      Scry.prepare_discards(
        %{state | pending_choice: nil},
        pending.spec,
        selected,
        options[:catalog]
      )

    rule = Program.sequence(inline ++ pending.continuation)

    result =
      if mode == :execute,
        do: Program.run(cleared, rule, options),
        else: Program.preview_transition(cleared, rule, options)

    marker = %{op: :scry_discards_chosen, owner: pending.spec.owner, cards: selected}

    case result do
      {next, trace} ->
        {next, cleanup} = complete(next, pending)
        {next, [marker] ++ prefix ++ trace ++ cleanup}

      {:chance, next, trace, effect} ->
        {:chance, next, [marker] ++ prefix ++ trace, effect}
    end
  end

  defp resume(%State{pending_choice: %{spec: %ChoosePlayer{}}} = state, selected, options, mode) do
    _ = validate_state!(state)
    unless selected in available(state), do: raise(ArgumentError, "illegal player selection")
    pending = state.pending_choice
    options = Keyword.put(options, :catalog, pending.catalog || Keyword.get(options, :catalog))
    target = selected

    body = Program.bind_targets(pending.spec.body, %{chosen_player: target})

    rule = Program.sequence([body | pending.continuation])
    cleared = %{state | pending_choice: nil}

    result =
      if mode == :execute,
        do: Program.run(cleared, rule, options),
        else: Program.preview_transition(cleared, rule, options)

    marker = %{
      op: :player_chosen,
      owner: pending.spec.owner,
      target: target
    }

    case result do
      {next, trace} ->
        {next, cleanup} = complete(next, pending)
        {next, [marker | trace] ++ cleanup}

      {:chance, next, trace, effect} ->
        {:chance, next, [marker | trace], effect}
    end
  end

  defp resume(%State{pending_choice: %{spec: %ChooseEnemy{}}} = state, selected, options, mode) do
    _ = validate_state!(state)
    unless selected in available(state), do: raise(ArgumentError, "illegal enemy selection")
    pending = state.pending_choice
    options = Keyword.put(options, :catalog, pending.catalog || Keyword.get(options, :catalog))
    target = if pending.spec.optional, do: List.first(selected), else: selected

    body =
      if is_nil(target),
        do: pending.spec.if_none,
        else: Program.bind_targets(pending.spec.body, %{chosen_enemy: target})

    rule = Program.sequence([body | pending.continuation])
    cleared = %{state | pending_choice: nil}

    result =
      if mode == :execute,
        do: Program.run(cleared, rule, options),
        else: Program.preview_transition(cleared, rule, options)

    marker = %{
      op: :enemy_chosen,
      owner: pending.spec.owner,
      scope: pending.spec.scope,
      target: target
    }

    case result do
      {next, trace} ->
        {next, cleanup} = complete(next, pending)
        {next, [marker | trace] ++ cleanup}

      {:chance, next, trace, effect} ->
        {:chance, next, [marker | trace], effect}
    end
  end

  defp resume(%State{pending_choice: %{spec: %ChooseOption{}}} = state, selected, options, mode) do
    _ = validate_state!(state)
    unless selected in available(state), do: raise(ArgumentError, "illegal printed option")
    pending = state.pending_choice
    options = Keyword.put(options, :catalog, pending.catalog || Keyword.get(options, :catalog))
    body = Enum.fetch!(pending.spec.options, selected)
    rule = Program.sequence([body | pending.continuation])
    cleared = %{state | pending_choice: nil}

    result =
      if mode == :execute,
        do: Program.run(cleared, rule, options),
        else: Program.preview_transition(cleared, rule, options)

    marker = %{op: :option_chosen, owner: pending.spec.owner, option: selected}

    case result do
      {next, trace} ->
        {next, cleanup} = complete(next, pending)
        {next, [marker | trace] ++ cleanup}

      {:chance, next, trace, effect} ->
        {:chance, next, [marker | trace], effect}
    end
  end

  defp resume(state, selected, options, mode) do
    _ = validate_state!(state)
    unless selected in available(state), do: raise(ArgumentError, "illegal card selection")
    pending = state.pending_choice
    options = Keyword.put(options, :catalog, pending.catalog || Keyword.get(options, :catalog))
    live = Map.fetch!(State.zones!(state, pending.spec.owner), pending.spec.zone)

    unless Enum.all?(selected, &(&1 in live)),
      do: raise(ArgumentError, "selected copy left its source zone")

    context = %{selection_count: length(selected)}

    rules =
      Enum.map(order_selected(state, pending, selected), fn copy ->
        pending.spec.body
        |> Program.bind_targets(%{chosen_card: copy})
        |> Program.bind_context(context)
      end)

    after_selection = Program.bind_context(pending.spec.after_selection, context)
    continuation = [after_selection | pending.continuation]
    state = %{state | pending_choice: nil}

    {state, rules, prefix} =
      if pending.spec.timing == :simultaneous do
        {state, trace} = transfer_batch(state, rules, options)
        {state, continuation, trace}
      else
        {state, rules ++ continuation, []}
      end

    rule = Program.sequence(rules)

    result =
      if mode == :execute,
        do: Program.run(state, rule, options),
        else: Program.preview_transition(state, rule, options)

    marker = %{
      op: :cards_chosen,
      owner: pending.spec.owner,
      zone: pending.spec.zone,
      cards: selected
    }

    case result do
      {next, trace} ->
        {next, cleanup} = complete(next, pending)
        {next, [marker] ++ prefix ++ trace ++ cleanup}

      {:chance, next, trace, effect} ->
        {:chance, next, [marker] ++ prefix ++ trace, effect}
    end
  end

  defp order_selected(_state, %{spec: %{order_by: :source}}, selected), do: selected

  defp order_selected(state, pending, selected),
    do: CardCost.order_copies(selected, state, pending.catalog, pending.spec.owner)

  defp transfer_batch(state, [], _options), do: {state, []}

  defp transfer_batch(state, moves, options) do
    if Keyword.get(options, :combat, false) and State.outcome(state) != :ongoing do
      {state, []}
    else
      CardMove.resolve_batch(state, moves, catalog: Keyword.get(options, :catalog))
    end
  end

  defp complete(%State{pending_choice: %PendingChoice{} = next} = state, pending),
    do:
      {%{
         state
         | pending_choice: %{next | completion: pending.completion, ethereal: pending.ethereal}
       }, []}

  defp complete(state, %PendingChoice{completion: nil}), do: {state, []}

  defp complete(state, %PendingChoice{completion: %{owner: owner, copy: copy, card: card}}) do
    {state, cleanup} = CardPlay.complete_or_wait(state, owner, copy, card)
    {state, [cleanup]}
  end

  def observe(nil), do: nil

  def observe(%PendingChoice{} = choice),
    do: %{
      spec: Program.mechanics(choice.spec),
      minimum: choice.minimum,
      maximum: choice.maximum,
      candidates: choice.candidates,
      continuation: Enum.map(choice.continuation, &Program.mechanics/1),
      completion:
        if(choice.completion, do: Map.take(choice.completion, [:owner, :copy]), else: nil),
      ethereal: choice.ethereal
    }

  def validate_state!(%State{pending_choice: nil} = state), do: state

  def validate_state!(
        %State{pending_choice: %PendingChoice{spec: %Shivs{op: :shiv_overflow} = spec} = choice} =
          state
      ) do
    unless match?(%Quantity{unit: :count, expression: {:literal, n}} when n > 0, spec.count) and
             Shivs.count(state, spec.owner) == Shivs.capacity() and
             choice.candidates == Shivs.targets(state, spec.owner) and
             choice.candidates != [] and choice.minimum == 0 and choice.maximum == 1 and
             is_boolean(choice.ethereal),
           do: raise(ArgumentError, "Shiv overflow snapshot disagrees with pool or targets")

    validate_completion!(state, choice)
    state
  end

  def validate_state!(%State{pending_choice: %PendingChoice{spec: %Scry{}} = choice} = state) do
    live = Scry.candidates(state, choice.spec)
    known = State.zones!(state, choice.spec.owner).known_top

    unless choice.candidates == live and live != [] and
             live == Enum.take(known, length(live)) and choice.minimum == 0 and
             choice.maximum == length(live) and is_boolean(choice.ethereal),
           do: raise(ArgumentError, "Scry choice snapshot disagrees with revealed draw top")

    validate_completion!(state, choice)
    state
  end

  def validate_state!(
        %State{pending_choice: %PendingChoice{spec: %ChoosePlayer{}} = choice} = state
      ) do
    unless choice.candidates == ChoosePlayer.candidates(state, choice.spec) and
             choice.candidates != [] and
             choice.minimum == 1 and choice.maximum == 1 and is_boolean(choice.ethereal),
           do: raise(ArgumentError, "player choice snapshot disagrees with living targets")

    validate_completion!(state, choice)
    state
  end

  def validate_state!(
        %State{pending_choice: %PendingChoice{spec: %ChooseEnemy{}} = choice} = state
      ) do
    minimum = if choice.spec.optional, do: 0, else: 1

    unless choice.candidates == ChooseEnemy.candidates(state, choice.spec) and
             choice.candidates != [] and
             choice.minimum == minimum and choice.maximum == 1 and
             is_boolean(choice.ethereal),
           do: raise(ArgumentError, "enemy choice snapshot disagrees with living targets")

    validate_completion!(state, choice)
    state
  end

  def validate_state!(
        %State{pending_choice: %PendingChoice{spec: %ChooseOption{} = spec} = choice} = state
      ) do
    unless State.actor!(state, spec.owner).role == :player and
             choice.candidates == ChooseOption.candidates(spec) and
             choice.minimum == 1 and choice.maximum == 1 and is_boolean(choice.ethereal),
           do: raise(ArgumentError, "option choice snapshot disagrees with its rule branches")

    validate_completion!(state, choice)
    state
  end

  def validate_state!(%State{pending_choice: %PendingChoice{} = choice} = state) do
    if choice.spec.zone == :draw do
      zones = State.zones!(state, choice.spec.owner)

      unless zones.known_draw == Enum.sort(zones.draw),
        do: raise(ArgumentError, "draw search must reveal unordered contents")
    end

    if choice.spec.order_by == :energy_desc and not is_struct(choice.catalog, Catalog),
      do: raise(ArgumentError, "energy-ordered choices require a catalog snapshot")

    live = candidates(state, choice.spec, choice.catalog)
    raw_maximum = Quantity.evaluate(choice.spec.maximum, state, choice.catalog)
    raw_minimum = Quantity.evaluate(choice.spec.minimum, state, choice.catalog)
    maximum = min(raw_maximum, length(live))
    minimum = min(raw_minimum, maximum)

    unless raw_minimum <= raw_maximum and live == choice.candidates and choice.maximum == maximum and
             choice.minimum == minimum and maximum > 0 and is_boolean(choice.ethereal),
           do: raise(ArgumentError, "choice snapshot disagrees with its source or bounds")

    validate_completion!(state, choice)
    state
  end

  defp validate_completion!(state, choice) do
    if choice.completion do
      completion = choice.completion
      zones = State.zones!(state, completion.owner)

      unless Enum.any?(Spire.CardMove.zones(), &(completion.copy in Map.fetch!(zones, &1))),
        do: raise(ArgumentError, "pending card completion has no physical copy")
    end
  end

  defp candidates(state, spec, catalog) do
    copies = Map.fetch!(State.zones!(state, spec.owner), spec.zone)
    copies = if spec.zone == :draw, do: Enum.sort(copies), else: copies

    copies =
      if spec.filter == CardFilter.all([]) do
        copies
      else
        unless is_struct(catalog, Catalog),
          do: raise(ArgumentError, "filtered choices require catalog context")

        Enum.filter(copies, &CardFilter.evaluate(spec.filter, Catalog.card!(catalog, state, &1)))
      end

    Enum.filter(copies, fn copy ->
      spec.condition
      |> Spire.Condition.bind_targets(%{chosen_card: copy})
      |> Spire.Condition.evaluate(state, catalog)
    end)
  end
end
