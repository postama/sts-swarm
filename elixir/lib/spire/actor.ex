defmodule Spire.Actor do
  @moduledoc "Resource-bearing combat participant; identity belongs to State, not mechanics."
  @enforce_keys [:role, :hp, :max_hp]
  defstruct [
    :role,
    :hp,
    :max_hp,
    block: 0,
    energy: 0,
    strength: 0,
    weak: 0,
    vulnerable: 0,
    miracles: 0
  ]

  @type t :: %__MODULE__{
          role: :player | :enemy,
          hp: non_neg_integer(),
          max_hp: pos_integer(),
          block: non_neg_integer(),
          energy: non_neg_integer(),
          strength: non_neg_integer(),
          weak: non_neg_integer(),
          miracles: non_neg_integer(),
          vulnerable: non_neg_integer()
        }

  def new(role, hp, max_hp, options \\ []) do
    actor = struct!(__MODULE__, Keyword.merge(options, role: role, hp: hp, max_hp: max_hp))
    validate!(actor)
  end

  @doc "A newly defeated enemy loses combat tokens; report cleanup separately from damage absorption."
  def finish_hp_change(
        %__MODULE__{role: :enemy, hp: old},
        %__MODULE__{role: :enemy, hp: 0} = actor
      )
      when old > 0 do
    cleared = Map.take(Map.from_struct(actor), [:block, :strength, :weak, :vulnerable])
    {%{actor | block: 0, strength: 0, weak: 0, vulnerable: 0}, cleared}
  end

  def finish_hp_change(%__MODULE__{}, %__MODULE__{} = actor),
    do: {actor, %{block: 0, strength: 0, weak: 0, vulnerable: 0}}

  def validate!(%__MODULE__{} = actor) do
    unless actor.role in [:player, :enemy] and is_integer(actor.max_hp) and actor.max_hp > 0 and
             is_integer(actor.hp) and actor.hp >= 0 and actor.hp <= actor.max_hp and
             is_integer(actor.block) and actor.block >= 0 and
             (actor.role != :player or actor.block <= 20) and
             is_integer(actor.energy) and actor.energy in 0..6 and
             is_integer(actor.strength) and actor.strength in 0..8 and
             is_integer(actor.weak) and actor.weak in 0..3 and
             is_integer(actor.vulnerable) and actor.vulnerable in 0..3 and
             is_integer(actor.miracles) and actor.miracles in 0..5 and
             (actor.role == :player or actor.miracles == 0) do
      raise ArgumentError, "invalid actor resources"
    end

    actor
  end
end
