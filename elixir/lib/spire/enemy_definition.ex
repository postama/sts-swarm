defmodule Spire.EnemyDefinition do
  @moduledoc "Immutable starting resources and action pattern shared by physical enemy instances."
  alias Spire.{Actor, EnemyPattern}

  @enforce_keys [:key, :hp, :pattern]
  defstruct [:key, :hp, :pattern]
  @type t :: %__MODULE__{}

  def new(key, hp, pattern) when is_binary(key) and key != "" and is_integer(hp) and hp > 0 do
    %__MODULE__{key: key, hp: hp, pattern: EnemyPattern.coerce(pattern)}
  end

  def actor(%__MODULE__{hp: hp}), do: Actor.new(:enemy, hp, hp)

  def mechanics(%__MODULE__{} = enemy) do
    %{
      starting_hp: Spire.Quantity.mechanics(Spire.Quantity.literal(:hp, enemy.hp)),
      pattern: EnemyPattern.mechanics(enemy.pattern)
    }
  end
end
