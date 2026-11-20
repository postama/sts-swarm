defmodule Spire.StanceChange do
  @moduledoc "An ordinary stance transition; re-entering the current stance is ignored."
  alias Spire.{Effect, Event, Quantity, Reactions, Resolver, Stance, State, Target}
  @enforce_keys [:owner, :stance]
  defstruct [:owner, :stance]
  @type t :: %__MODULE__{}

  def new(owner, stance) do
    unless Target.valid?(owner) and stance in Stance.values(),
      do: raise(ArgumentError, "invalid stance transition")

    %__MODULE__{owner: owner, stance: stance}
  end

  def bind_targets(rule, bindings), do: new(Target.bind(rule.owner, bindings), rule.stance)

  def mechanics(rule),
    do: %{
      op: :change_stance,
      owner: Target.mechanics(rule.owner),
      stance: Stance.mechanics(rule.stance)
    }

  def resolve(state, rule) do
    from = State.stance!(state, rule.owner)
    changed = from != rule.stance
    exit_energy = if changed, do: Stance.rules(from).exit_energy, else: 0

    {state, trace} =
      if exit_energy > 0 do
        {next, result} =
          Resolver.resolve(
            state,
            Effect.gain_energy(rule.owner, Quantity.literal(:energy, exit_energy))
          )

        {next, [result]}
      else
        {state, []}
      end

    state =
      if changed do
        state
        |> State.put_stance(rule.owner, rule.stance)
        |> Reactions.record(Event.new(:stance_changed, rule.owner, Quantity.literal(:count, 1)))
      else
        state
      end

    {state,
     trace ++
       [
         %{
           op: :change_stance,
           owner: rule.owner,
           from: from,
           to: rule.stance,
           changed: changed,
           exit_energy: exit_energy
         }
       ]}
  end
end
