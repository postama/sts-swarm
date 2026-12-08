defmodule Spire.Reactions do
  @moduledoc "Queues matched abilities without resolving them inside printed card text."
  alias Spire.{Condition, Event, Program, State, Trigger}

  def register(%State{} = state, id, %Trigger{} = trigger) when is_binary(id) do
    unless is_nil(trigger.card) or is_binary(trigger.card),
      do: raise(ArgumentError, "bind a trigger's card filter before registration")

    if Map.has_key?(state.reactions.triggers, id),
      do: raise(ArgumentError, "duplicate trigger instance")

    triggers = Map.put(state.reactions.triggers, id, trigger)
    %{state | reactions: %{state.reactions | triggers: triggers}}
  end

  @doc "Stops future matching; already queued abilities keep their bound rule and conditions."
  def unregister(%State{} = state, id) do
    %{
      state
      | reactions: %{
          state.reactions
          | triggers: Map.delete(state.reactions.triggers, id),
            one_shots: List.delete(state.reactions.one_shots, id)
        }
    }
  end

  @doc "Registers a fresh ability that is removed as soon as its first eligible occurrence queues."
  def schedule(%State{} = state, %Trigger{} = trigger) do
    number =
      Stream.iterate(state.reactions.next_schedule, &(&1 + 1))
      |> Enum.find(fn n ->
        not Map.has_key?(state.reactions.triggers, "@scheduled/" <> Integer.to_string(n))
      end)

    id = "@scheduled/" <> Integer.to_string(number)
    state = register(state, id, trigger)

    {%{
       state
       | reactions: %{
           state.reactions
           | next_schedule: number + 1,
             one_shots: Enum.sort([id | state.reactions.one_shots])
         }
     }, id}
  end

  def record_all(state, events), do: Enum.reduce(events, state, &record(&2, &1))

  def record(%State{} = state, %Event{} = event) do
    record_window(state, [event])
  end

  @doc "Queues events from one simultaneous timing window, including first-turn start/combat abilities."
  def record_window(%State{} = state, events) when is_list(events) do
    state = Spire.CombatStats.record_window(state, events)
    state = Spire.TurnStats.record_window(state, events)
    # Sorting makes storage reproducible; no resolution order is selected here.
    batch = state.reactions.next_batch
    state = %{state | reactions: %{state.reactions | next_batch: batch + 1}}

    Enum.reduce(events, state, fn event, state ->
      next = queue_event(state, event, batch)

      if event.type == :attack_played do
        {next, _} = Spire.PowerChange.expire_after_attack(next, event.actor)
        next
      else
        next
      end
    end)
    |> Spire.CardAttachment.flush_terminal()
  end

  defp queue_event(state, %Event{} = event, batch) do
    _ = State.actor!(state, event.actor)
    if event.target, do: State.actor!(state, event.target)

    Enum.reduce(Enum.sort(state.reactions.triggers), state, fn {id, trigger}, current ->
      queue_trigger(current, id, trigger, event, batch)
    end)
  end

  defp queue_trigger(state, id, trigger, event, batch) do
    with true <- matches?(state, trigger, event),
         true <- eligible?(state, id, trigger),
         captured <- Trigger.capture(trigger, event),
         true <- Condition.evaluate(captured.condition, state) do
      reaction = %{
        id: state.reactions.next_id,
        batch: batch,
        trigger: id,
        body: captured.body,
        condition: captured.resolution_condition
      }

      reactions = state.reactions

      state = %{
        state
        | reactions: %{
            reactions
            | pending: reactions.pending ++ [reaction],
              next_id: reactions.next_id + 1,
              turn_uses: Map.update(reactions.turn_uses, id, 1, &(&1 + 1)),
              combat_uses: Map.update(reactions.combat_uses, id, 1, &(&1 + 1))
          }
      }

      if id in reactions.one_shots, do: unregister(state, id), else: state
    else
      _ -> state
    end
  end

  @doc "Tests one installed ability's shared event-time guard and usage allowance."
  def activatable?(state, id, event) do
    case Map.get(state.reactions.triggers, id) do
      nil ->
        false

      trigger ->
        matches?(state, trigger, event) and eligible?(state, id, trigger) and
          Condition.evaluate(Trigger.capture(trigger, event).condition, state)
    end
  end

  @doc "Reserves one manually chosen ability without broadcasting an automatic timing event."
  def activate(state, id, event) do
    unless state.reactions.pending == [] and is_nil(state.pending_choice) and
             activatable?(state, id, event),
           do: raise(ArgumentError, "ability is unavailable for manual activation")

    batch = state.reactions.next_batch
    reaction_id = state.reactions.next_id
    trigger = Map.fetch!(state.reactions.triggers, id)
    state = %{state | reactions: %{state.reactions | next_batch: batch + 1}}
    {queue_trigger(state, id, trigger, event, batch), reaction_id}
  end

  @doc "All reactions to the earliest unresolved event; the caller chooses among simultaneous abilities."
  def available(%State{pending_choice: choice}) when not is_nil(choice), do: []
  def available(%State{reactions: %{pending: []}}), do: []

  def available(%State{reactions: %{pending: [first | rest]}}),
    do: [first | Enum.take_while(rest, &(&1.batch == first.batch))] |> Enum.map(& &1.id)

  def resolve(%State{} = state, id, options \\ []) do
    {state, pending} = take!(state, id)

    result =
      if Condition.evaluate(pending.condition, state) do
        {next, trace} = Program.run(state, pending.body, options)
        {next, [%{op: :reaction_resolved, id: id, trigger: pending.trigger} | trace]}
      else
        {state, [%{op: :reaction_skipped, id: id, trigger: pending.trigger}]}
      end

    Program.after_result(result, options)
  end

  def preview(%State{} = state, id, options \\ []) do
    case preview_transition(state, id, options) do
      {state, trace} ->
        Spire.Choices.result(state, trace)

      {:chance, state, trace, effect} ->
        %{
          status: :requires_chance,
          observation: State.observe(state),
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  @doc false
  def preview_transition(%State{} = state, id, options \\ []) do
    {state, pending} = take!(state, id)

    result =
      if Condition.evaluate(pending.condition, state) do
        marker = %{op: :reaction_resolved, id: id, trigger: pending.trigger}

        case Program.preview_transition(state, pending.body, options) do
          {next, trace} -> {next, [marker | trace]}
          {:chance, next, trace, effect} -> {:chance, next, [marker | trace], effect}
        end
      else
        {state, [%{op: :reaction_skipped, id: id, trigger: pending.trigger}]}
      end

    Program.after_result(result, Keyword.put(options, :preview, true))
  end

  def reset_turn(%State{} = state) do
    if state.reactions.pending != [] or not is_nil(state.pending_choice) or
         state.reaction_continuations != [] or map_size(state.card_play_snapshots) > 0,
       do: raise(ArgumentError, "resolve pending reactions before turn reset")

    %{state | reactions: %{state.reactions | turn_uses: %{}}, turn_stats: %{}, card_history: []}
  end

  def observe(reactions) do
    %{
      triggers:
        Map.new(reactions.triggers, fn {id, trigger} -> {id, Trigger.mechanics(trigger)} end),
      pending:
        Enum.map(reactions.pending, fn pending ->
          pending
          |> Map.take([:id, :batch, :trigger])
          |> Map.merge(pending_mechanics(pending))
        end),
      turn_uses: reactions.turn_uses,
      combat_uses: reactions.combat_uses,
      next_id: reactions.next_id,
      next_batch: reactions.next_batch,
      one_shots: reactions.one_shots,
      next_schedule: reactions.next_schedule
    }
  end

  @doc false
  def pending_mechanics(pending),
    do: %{
      body: Program.mechanics(pending.body),
      condition: Condition.mechanics(pending.condition)
    }

  @doc "Dormant copy-bound rules in the hidden draw pile are private worker data."
  def observe_public(%State{} = state) do
    hidden =
      state.zones
      |> Map.values()
      |> Enum.flat_map(&(&1.draw -- (&1.known_top ++ &1.known_draw)))
      |> MapSet.new()

    hidden_ids =
      state.reactions.triggers
      |> Enum.filter(fn {_id, trigger} ->
        not is_nil(trigger.card) and MapSet.member?(hidden, trigger.card)
      end)
      |> Enum.map(&elem(&1, 0))

    reactions = state.reactions

    observe(%{
      reactions
      | triggers: Map.drop(reactions.triggers, hidden_ids),
        one_shots: reactions.one_shots -- hidden_ids,
        turn_uses: Map.drop(reactions.turn_uses, hidden_ids),
        combat_uses: Map.drop(reactions.combat_uses, hidden_ids)
    })
  end

  defp take!(state, id) do
    unless id in available(state), do: raise(ArgumentError, "reaction is not currently available")
    pending = Enum.find(state.reactions.pending, &(&1.id == id))
    reactions = %{state.reactions | pending: Enum.reject(state.reactions.pending, &(&1.id == id))}
    {%{state | reactions: reactions}, pending}
  end

  defp matches?(state, trigger, event),
    do:
      trigger.event == event.type and (is_nil(trigger.actor) or trigger.actor == event.actor) and
        (is_nil(trigger.actor_role) or State.actor!(state, event.actor).role == trigger.actor_role) and
        (is_nil(trigger.card) or trigger.card == event.card) and
        (is_nil(trigger.card_filter) or
           (not is_nil(event.card_traits) and
              Spire.CardFilter.evaluate(trigger.card_filter, event.card_traits)))

  defp eligible?(state, id, trigger) do
    within?(Map.get(state.reactions.turn_uses, id, 0), trigger.max_per_turn) and
      within?(Map.get(state.reactions.combat_uses, id, 0), trigger.max_per_combat)
  end

  defp within?(_count, nil), do: true
  defp within?(count, limit), do: count < limit
end
