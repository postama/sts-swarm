defmodule Spire.EnemyDefinition do
  @moduledoc "Immutable starting resources and action pattern shared by physical enemy instances."
  alias Spire.{Actor, EnemyPattern}

  @enforce_keys [:key, :hp, :pattern]
  defstruct [:key, :hp, :pattern, traits: []]
  @type t :: %__MODULE__{}

  def new(key, hp, pattern, options \\ [])
      when is_binary(key) and key != "" and is_integer(hp) and hp > 0 do
    definition =
      struct!(
        __MODULE__,
        Keyword.merge(options, key: key, hp: hp, pattern: EnemyPattern.coerce(pattern))
      )

    _ = actor(definition)
    definition
  end

  def actor(%__MODULE__{hp: hp, traits: traits}),
    do: Actor.new(:enemy, hp, hp, enemy_traits: traits)

  def mechanics(%__MODULE__{} = enemy) do
    %{
      starting_hp: Spire.Quantity.mechanics(Spire.Quantity.literal(:hp, enemy.hp)),
      traits: enemy.traits,
      pattern: EnemyPattern.mechanics(enemy.pattern)
    }
  end
end
