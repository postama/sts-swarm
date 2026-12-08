defmodule Spire.Content.BoardGame.Monsters.RecoveryBosses do
  @moduledoc false
  alias Spire.{Effect, EnemyDefinition, EnemyPattern, PowerChange, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.{Dazed, Slimed}
  alias Spire.Content.BoardGame.Powers.{ChampAnger, Haste, TimeWarp}
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions, do: champs() ++ time_eaters()

  defp champs do
    self = Target.relative(:self)

    clear = [
      Effect.remove_weak(self, Quantity.resource(self, :weak)),
      Effect.remove_vulnerable(self, Quantity.resource(self, :vulnerable))
    ]

    for {suffix, hp, damage, fury} <- [{"", 40, 5, 1}, {"_a10", 45, 6, 2}] do
      script = [
        move([hit([4], :party)], next_index: 1),
        move([weak(1, :party), strength(1)], next_index: 2),
        move([hit([damage], :party), block(3)], next_index: 0),
        move(clear, next_index: 4),
        move([hit([4, 4], :party)], next_index: 5),
        move([strength(fury)], next_index: 4)
      ]

      setup = apply_power(self, ChampAnger.definition(hp), 1)
      EnemyDefinition.new("BGChamp" <> suffix, hp, EnemyPattern.new(script: script, setup: setup))
    end
  end

  defp time_eaters do
    self = Target.relative(:self)
    party = Target.relative(:all_players)
    warp = fn limit -> apply_power(party, TimeWarp.definition(), limit) end

    for {suffix, hp, heal, hit, daze} <- [
          {"", 60, 30, 2, []},
          {"_a10", 64, 32, 3, [status(Dazed.base(), 1, :draw_top, :party)]}
        ] do
      script = [
        move([hit([hit, hit], :party), warp.(4)]),
        move([status(Slimed.base(), 3, :discard, :party), warp.(3)]),
        move([hit([6], :party)] ++ daze ++ [strength(1), warp.(5)])
      ]

      setup = Program.sequence([apply_power(self, Haste.definition(heal), 1), warp.(5)])
      pattern = EnemyPattern.new(script: script, loop_start: 0, setup: setup)
      EnemyDefinition.new("BGTimeEater" <> suffix, hp, pattern)
    end
  end

  defp apply_power(owner, power, amount) do
    PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, amount))
  end
end
