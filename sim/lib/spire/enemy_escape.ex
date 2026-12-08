defmodule Spire.EnemyEscape do
  @moduledoc "Removes an enemy from combat without an HP-loss or defeat event."
  alias Spire.{
    Actor,
    CardAttachment,
    Effect,
    Power,
    PowerChange,
    Quantity,
    Resolver,
    State,
    Target
  }

  @enforce_keys [:owner, :row_player]
  defstruct [:owner, :row_player]
  @type t :: %__MODULE__{}

  def new(owner, row_player) do
    unless Target.valid?(owner) and Target.valid?(row_player),
      do: raise(ArgumentError, "invalid escape participants")

    %__MODULE__{owner: owner, row_player: row_player}
  end

  def bind_targets(rule, bindings),
    do: new(Target.bind(rule.owner, bindings), Target.bind(rule.row_player, bindings))

  def mechanics(rule),
    do: %{
      op: :enemy_escape,
      owner: Target.mechanics(rule.owner),
      row_player: Target.mechanics(rule.row_player),
      defeat: false
    }

  def resolve(state, rule) do
    before = State.actor!(state, rule.owner)

    unless before.role == :enemy and before.hp > 0,
      do: raise(ArgumentError, "escape requires a living enemy")

    stolen = Power.escape_gold_cost(state, rule.owner)

    {state, trace} =
      if stolen > 0 do
        {next, result} =
          Resolver.resolve(
            state,
            Effect.lose_gold(rule.row_player, Quantity.literal(:gold, stolen))
          )

        {next, [result]}
      else
        {state, []}
      end

    {after_actor, _cleared} = Actor.finish_hp_change(before, %{before | hp: 0})
    state = State.put_actor(state, rule.owner, after_actor)
    state = PowerChange.retire_owner(state, rule.owner)
    state = %{state | escaped: Enum.sort([rule.owner | state.escaped])}
    {state, released} = CardAttachment.release_target(state, rule.owner)

    {state,
     trace ++ [%{op: :enemy_escape, owner: rule.owner, hp_at_escape: before.hp}] ++ released}
  end

  def validate_state!(state) do
    unless is_list(state.escaped) and state.escaped == Enum.sort(Enum.uniq(state.escaped)) and
             Enum.all?(state.escaped, &match?(%{role: :enemy, hp: 0}, state.actors[&1])),
           do: raise(ArgumentError, "invalid escaped enemy storage")

    state
  end
end
