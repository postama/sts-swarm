defmodule Spire.Stance do
  @moduledoc "Shared board-game stance relationships, rulebook v2.30 p.17."
  alias Spire.Quantity

  @rules %{
    neutral: %{hit_bonus: 0, exit_energy: 0, end_turn_damage: 0},
    calm: %{hit_bonus: 0, exit_energy: 2, end_turn_damage: 0},
    wrath: %{hit_bonus: 1, exit_energy: 0, end_turn_damage: 1}
  }
  def values, do: [:neutral, :calm, :wrath]
  def rules(stance), do: Map.fetch!(@rules, stance)

  def mechanics(stance) do
    rule = rules(stance)

    %{
      stance: stance,
      hit_bonus: Quantity.mechanics(Quantity.literal(:damage, rule.hit_bonus)),
      exit_energy: Quantity.mechanics(Quantity.literal(:energy, rule.exit_energy)),
      end_turn_damage: Quantity.mechanics(Quantity.literal(:damage, rule.end_turn_damage))
    }
  end

  def validate_state!(state) do
    players = for {id, actor} <- state.actors, actor.role == :player, do: id

    unless Enum.sort(Map.keys(state.stances)) == Enum.sort(players) and
             Enum.all?(state.stances, fn {_, stance} -> stance in values() end),
           do: raise(ArgumentError, "stances must cover exactly the player actors")

    state
  end
end
