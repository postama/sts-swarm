defmodule Spire.Content.BoardGame.Monsters.SlimeBoss do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern, Power, PowerChange, Quantity, Summon, Target}
  alias Spire.Content.BoardGame.Cards.Slimed
  alias Spire.Content.BoardGame.Monsters.Exordium
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    for {suffix, hp, slimed} <- [{"", 22, 3}, {"_a10", 23, 4}] do
      script = [
        move([status(Slimed.base(), slimed, :discard, :party)]),
        move([hit([3], :party), status(Slimed.base(), 2, :discard, :party)]),
        move([hit([6], :party)])
      ]

      effect =
        PowerChange.new(:apply_power, Target.relative(:self), split_power(suffix), count(1))

      pattern = EnemyPattern.new(script: script, loop_start: 0, setup: effect)
      EnemyDefinition.new("BGSlimeBoss" <> suffix, hp, pattern)
    end
  end

  def split_power(suffix \\ "") do
    monsters = Map.new(Exordium.definitions(), &{&1.key, &1})
    large = roster(monsters, "BGAcidSlime_L_hard_", ["4SW", "SW4", "W4S", "W4S"], suffix)
    acid = roster(monsters, "BGAcidSlime_M_", ["CAL", "LCA", "ALC", "LAC"], "")
    spike = roster(monsters, "BGSpikeSlime_M_", ["2DV", "V2D", "DV2", "VD2"], "")
    extra = if suffix == "_a10", do: strength(1)
    self = Target.relative(:self)

    Power.new("Split", [],
      max_stacks: 1,
      death_arrival: [
        Summon.new(self, large, count(1), pool: "large_acid_slime", on_arrival: extra),
        Summon.new(self, acid, count(1), pool: "acid_slime_medium"),
        Summon.new(self, spike, count(1), pool: "spike_slime_medium")
      ]
    )
  end

  defp roster(monsters, base, symbols, suffix) do
    Enum.map(symbols, &Map.fetch!(monsters, base <> &1 <> suffix))
  end

  defp count(n), do: Quantity.literal(:count, n)
end
