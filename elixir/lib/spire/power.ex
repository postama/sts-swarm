defmodule Spire.Power do
  @moduledoc "Immutable stacked triggered abilities; identity groups applications, never dispatches rules."
  alias Spire.{Condition, Program, Target, Trigger}
  @enforce_keys [:key, :triggers]
  defstruct [:key, :triggers]
  @type t :: %__MODULE__{}

  def new(key, triggers) when is_binary(key) and is_list(triggers) do
    Enum.each(triggers, fn
      %Trigger{card: nil} = trigger ->
        unless trigger.actor in [nil, Target.relative(:self)],
          do: raise(ArgumentError, "Power event actor must be its owner or unfiltered")

        _ = bind(trigger, "owner", 1)

      _ ->
        raise ArgumentError, "expected an owner-scoped Power trigger"
    end)

    %__MODULE__{key: key, triggers: triggers}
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
    do: %{triggers: Enum.map(power.triggers, &Trigger.mechanics/1)}
end
