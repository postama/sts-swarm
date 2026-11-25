defmodule Spire.Content.BoardGame.Monsters.Awakened do
  @moduledoc false
  alias Spire.{
    Effect,
    EnemyDefinition,
    EnemyPattern,
    Power,
    PowerChange,
    Program,
    Quantity,
    Summon,
    Target
  }

  alias Spire.Content.BoardGame.Cards.VoidCard
  alias Spire.Content.BoardGame.Powers.Curiosity
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    Enum.flat_map([false, true], fn hard ->
      successor = second_phase(hard)
      [first_phase(hard, successor), successor]
    end)
  end

  def rebirth(next) do
    self = Target.relative(:self)
    arrival = Summon.new(self, [next], count(1), hidden_roster: true, inherit_boss: true)
    Power.new("Unawakened", [], max_stacks: 1, death_arrival: [arrival])
  end

  defp first_phase(hard, successor) do
    heavy_hit = if hard, do: 6, else: 5

    moves = [
      move([hit([3], :party)]),
      move([hit([heavy_hit], :party)]),
      move([hit([2, 2], :party)])
    ]

    setup =
      Program.sequence([apply_power(Curiosity.definition()), apply_power(rebirth(successor))])

    pattern = EnemyPattern.new(setup: setup, script: moves, loop_start: 0)
    EnemyDefinition.new("BGAwakenedOne" <> suffix(hard), 50, pattern)
  end

  def second_phase(hard) do
    first_hit = if hard, do: 6, else: 7

    moves = [
      move([hit([first_hit], :party)]),
      move([hit([4], :party), status(VoidCard.base(), 2, :discard, :party)]),
      move([hit([3, 3], :party), strength(1)])
    ]

    start =
      if hard do
        highest = Quantity.as(:strength, Quantity.shared(:max_player_powers))
        Effect.gain_strength(Target.relative(:self), highest)
      else
        Program.sequence([])
      end

    pattern = EnemyPattern.new(setup: start, script: moves, loop_start: 0)
    EnemyDefinition.new("BGAwakenedOne2" <> suffix(hard), 50, pattern)
  end

  defp apply_power(power),
    do: PowerChange.new(:apply_power, Target.relative(:self), power, count(1))

  defp count(n), do: Quantity.literal(:count, n)
  defp suffix(true), do: "_a10"
  defp suffix(false), do: ""
end
