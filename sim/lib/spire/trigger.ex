defmodule Spire.Trigger do
  @moduledoc "Shared deterministic triggered ability, independent of its card/relic/power source."
  alias Spire.{CardFilter, CardRef, Condition, Event, Program, Quantity, Target}
  @enforce_keys [:event, :body]
  defstruct [
    :event,
    :body,
    :actor,
    :actor_role,
    :card,
    :card_filter,
    :max_per_turn,
    :max_per_combat,
    condition: %Condition{op: :all, arguments: []},
    resolution_condition: %Condition{op: :all, arguments: []}
  ]

  @type t :: %__MODULE__{}

  def new(event, body, options \\ []) do
    # Validate that the body has a supported structural representation.
    _ = Program.mechanics(body)
    trigger = struct!(__MODULE__, Keyword.merge(options, event: event, body: body))

    unless event in Event.types() and (is_nil(trigger.actor) or Target.valid?(trigger.actor)) and
             not match?({:event, _}, trigger.actor) and
             trigger.actor_role in [nil, :player, :enemy] and
             (is_nil(trigger.card) or CardRef.valid?(trigger.card)) and
             (is_nil(trigger.card_filter) or is_struct(trigger.card_filter, CardFilter)) and
             is_struct(trigger.condition, Condition) and
             is_struct(trigger.resolution_condition, Condition) and
             limit?(trigger.max_per_turn) and limit?(trigger.max_per_combat) do
      raise ArgumentError, "invalid triggered ability"
    end

    # Type-check event-amount expressions without replacing the stored definition.
    amount = Quantity.literal(Event.unit(event), 1)
    _ = Program.bind(trigger.body, amount)
    _ = Condition.bind(trigger.condition, amount)
    _ = Condition.bind(trigger.resolution_condition, amount)
    trigger
  end

  def mechanics(%__MODULE__{} = trigger) do
    %{
      event: trigger.event,
      actor: if(is_nil(trigger.actor), do: nil, else: Target.mechanics(trigger.actor)),
      actor_role: trigger.actor_role,
      card: if(is_nil(trigger.card), do: nil, else: CardRef.mechanics(trigger.card)),
      card_filter:
        if(trigger.card_filter, do: CardFilter.mechanics(trigger.card_filter), else: nil),
      body: Program.mechanics(trigger.body),
      condition: Condition.mechanics(trigger.condition),
      resolution_condition: Condition.mechanics(trigger.resolution_condition),
      max_per_turn: trigger.max_per_turn,
      max_per_combat: trigger.max_per_combat
    }
  end

  def bind_targets(%__MODULE__{} = trigger, bindings) do
    # A nested/future trigger owns its event scope; installation only binds its source context.
    bindings = Map.drop(bindings, [:event_actor, :event_target])

    %{
      trigger
      | actor: if(is_nil(trigger.actor), do: nil, else: Target.bind(trigger.actor, bindings)),
        card: if(is_nil(trigger.card), do: nil, else: CardRef.bind(trigger.card, bindings)),
        body: Program.bind_targets(trigger.body, bindings),
        condition: Condition.bind_targets(trigger.condition, bindings),
        resolution_condition: Condition.bind_targets(trigger.resolution_condition, bindings)
    }
  end

  @doc "Captures event actors and quantity, while resource reads and resolution guards remain live."
  def capture(%__MODULE__{} = trigger, %Event{} = event) do
    bindings = %{event_actor: event.actor, event_target: event.target}

    %{
      trigger
      | body: trigger.body |> Program.bind_targets(bindings) |> Program.bind(event.amount),
        condition:
          trigger.condition |> Condition.bind_targets(bindings) |> Condition.bind(event.amount),
        resolution_condition:
          trigger.resolution_condition
          |> Condition.bind_targets(bindings)
          |> Condition.bind(event.amount)
    }
  end

  defp limit?(nil), do: true
  defp limit?(value), do: is_integer(value) and value > 0
end
