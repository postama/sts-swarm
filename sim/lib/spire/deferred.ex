defmodule Spire.Deferred do
  @moduledoc "A structured one-shot ability installed now for a later matching event."
  alias Spire.{Condition, Program, Reactions, Trigger}
  @enforce_keys [:trigger]
  defstruct [:trigger]
  @type t :: %__MODULE__{trigger: Trigger.t()}
  def new(%Trigger{} = trigger), do: %__MODULE__{trigger: trigger}
  def bind_targets(rule, bindings), do: new(Trigger.bind_targets(rule.trigger, bindings))
  # A nested future trigger owns its event-amount scope. Capture an outer
  # event quantity in a Program.snapshot before creating this rule if needed.
  def bind(rule, _amount), do: rule

  def bind_context(rule, context) do
    trigger = rule.trigger

    new(%{
      trigger
      | body: Program.bind_context(trigger.body, context),
        condition: Condition.bind_context(trigger.condition, context),
        resolution_condition: Condition.bind_context(trigger.resolution_condition, context)
    })
  end

  def mechanics(rule),
    do: %{op: :defer, lifetime: :once, trigger: Trigger.mechanics(rule.trigger)}

  def resolve(state, rule) do
    {state, id} = Reactions.schedule(state, rule.trigger)
    {state, Map.put(mechanics(rule), :id, id)}
  end
end
