defmodule Spire.Power do
  @moduledoc "Immutable stacked triggered abilities; identity groups applications, never dispatches rules."
  alias Spire.{Condition, Program, Quantity, Target, Trigger}
  @enforce_keys [:key, :triggers]
  defstruct [:key, :triggers, :max_stacks]
  @type t :: %__MODULE__{}

  def new(key, triggers, options \\ []) when is_binary(key) and is_list(triggers) do
    max_stacks = Keyword.get(options, :max_stacks)

    unless Enum.all?(Keyword.keys(options), &(&1 == :max_stacks)) and
             (is_nil(max_stacks) or (is_integer(max_stacks) and max_stacks > 0)),
           do: raise(ArgumentError, "Power maximum stacks must be a positive integer or nil")

    Enum.each(triggers, fn
      %Trigger{card: nil} = trigger ->
        unless trigger.actor in [nil, Target.relative(:self)],
          do: raise(ArgumentError, "Power event actor must be its owner or unfiltered")

        _ = bind(trigger, "owner", 1)

      _ ->
        raise ArgumentError, "expected an owner-scoped Power trigger"
    end)

    %__MODULE__{key: key, triggers: triggers, max_stacks: max_stacks}
  end

  def bind(trigger, owner, stacks) do
    trigger = Trigger.bind_targets(trigger, %{self: owner})
    context = %{power_stacks: stacks}

    %{
      trigger
      | body: Program.bind_context(trigger.body, context),
        condition: Condition.bind_context(trigger.condition, context),
        resolution_condition: Condition.bind_context(trigger.resolution_condition, context)
    }
  end

  def mechanics(%__MODULE__{} = power),
    do: %{
      triggers: Enum.map(power.triggers, &Trigger.mechanics/1),
      max_stacks:
        if(is_nil(power.max_stacks),
          do: nil,
          else: Quantity.mechanics(Quantity.literal(:count, power.max_stacks))
        )
    }
end
