defmodule Spire.DrawControl do
  @moduledoc "Typed ordinary-draw restriction, cleared at the next player-turn reset."
  alias Spire.{State, Target}
  @enforce_keys [:owner, :blocked]
  defstruct [:owner, :blocked]
  @type t :: %__MODULE__{owner: Target.t(), blocked: boolean()}
  def new(owner, blocked) do
    unless Target.valid?(owner) and is_boolean(blocked),
      do: raise(ArgumentError, "invalid draw control")

    %__MODULE__{owner: owner, blocked: blocked}
  end

  def bind_targets(rule, bindings), do: new(Target.bind(rule.owner, bindings), rule.blocked)

  def mechanics(rule),
    do: %{
      op: :set_draw_blocked,
      owner: Target.mechanics(rule.owner),
      blocked: rule.blocked,
      expires: :next_turn_reset
    }

  def resolve(state, rule) do
    zones = State.zones!(state, rule.owner)
    next = State.put_zones(state, rule.owner, %{zones | draw_blocked: rule.blocked})
    {next, Map.merge(mechanics(rule), %{before: zones.draw_blocked, after: rule.blocked})}
  end
end
