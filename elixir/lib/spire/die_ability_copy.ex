defmodule Spire.DieAbilityCopy do
  @moduledoc "Selects one owned die relic ability without rerolling or changing the shared die."
  alias Spire.{
    ChooseOption,
    Condition,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Target,
    Trigger
  }

  @enforce_keys [:owner, :faces, :fallback]
  defstruct [:owner, :faces, :fallback]

  def new(owner, faces, fallback) when is_list(faces) and faces != [] do
    unless Target.valid?(owner) and Enum.all?(faces, &(&1 in 1..6)) and
             Enum.sort(Enum.uniq(faces)) == faces,
           do: raise(ArgumentError, "invalid die ability copy")

    _ = Program.mechanics(fallback)
    %__MODULE__{owner: owner, faces: faces, fallback: fallback}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        rule.faces,
        Program.bind_targets(rule.fallback, bindings)
      )

  def bind(rule, amount), do: %{rule | fallback: Program.bind(rule.fallback, amount)}

  def bind_context(rule, context),
    do: %{rule | fallback: Program.bind_context(rule.fallback, context)}

  def mechanics(rule) do
    %{
      op: :copy_die_relic_ability,
      owner: Target.mechanics(rule.owner),
      faces: Enum.map(rule.faces, &Quantity.mechanics(Quantity.literal(:die_face, &1))),
      fallback: Program.mechanics(rule.fallback),
      scope: :owned_noncopier_die_abilities
    }
  end

  def expand(state, rule) do
    candidates =
      for {key, entry} <- PowerChange.sources(state, rule.owner),
          PowerChange.source_kind(key) == :relic,
          entry.stacks > 0,
          trigger <- entry.definition.triggers,
          trigger.event == :die_locked and not is_struct(trigger.body, __MODULE__),
          face <- rule.faces,
          event = Event.new(:die_locked, rule.owner, Quantity.literal(:die_face, face)),
          captured = trigger |> Power.bind(rule.owner, entry.stacks) |> Trigger.capture(event),
          Condition.evaluate(captured.condition, state) do
        if captured.resolution_condition == Condition.all([]),
          do: captured.body,
          else: Program.conditional(captured.resolution_condition, captured.body)
      end

    case Enum.uniq(candidates) do
      [] -> rule.fallback
      [only] -> only
      options -> ChooseOption.new(rule.owner, options)
    end
  end
end
