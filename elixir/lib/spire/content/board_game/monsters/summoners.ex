defmodule Spire.Content.BoardGame.Monsters.Summoners do
  @moduledoc false
  alias Spire.{Condition, Deferred, Effect, EnemyDefinition, EnemyPattern, EnemySelection}
  alias Spire.{PowerChange, Program, Quantity, Summon, Target, Trigger}
  alias Spire.Content.BoardGame.Cards.{Burn, Dazed}
  alias Spire.Content.BoardGame.Monsters.{City, Exordium, Triggered}
  alias Spire.Content.BoardGame.Powers.Angry
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    basics =
      Map.new(
        Exordium.definitions() ++ City.definitions() ++ Triggered.definitions(),
        &{&1.key, &1}
      )

    daggers = dagger()
    orbs = bronze_orbs()

    acid_slimes(basics) ++
      orbs ++
      automatons(orbs) ++
      gremlins(basics) ++
      collectors(Map.fetch!(basics, "BGTorchHead")) ++ [daggers | reptomancers(daggers)]
  end

  defp acid_slimes(basics) do
    roster =
      for symbol <- ["CAL", "LCA", "ALC", "LAC"],
          do: Map.fetch!(basics, "BGAcidSlime_M_" <> symbol)

    arrival = summon(roster, 1, pool: "acid_slime_medium", limit: 4)

    deferred =
      Deferred.new(Trigger.new(:turn_start_before_draw, arrival, actor: Target.relative(:target)))

    for {suffix, hp, splash} <- [{"", 8, 1}, {"_a7", 9, 2}] do
      pattern =
        EnemyPattern.new(
          script: [
            move([hit([splash], :party)]),
            move([hit([4]), status(Dazed.base(), splash, :draw_top, :row)]),
            move([deferred])
          ],
          loop_start: 0
        )

      EnemyDefinition.new("BGAcidSlime_L" <> suffix, hp, pattern)
    end
  end

  defp bronze_orbs do
    targets = EnemySelection.summoner(Target.relative(:self))
    protect = Effect.gain_block(targets, Quantity.literal(:block, 3))

    actions = %{
      ?3 => [hit([3])],
      ?D => [hit([2]), status(Dazed.base(), 1, :draw_top, :row)],
      ?B => [protect]
    }

    for pattern <- ["3DB", "3BD", "DB3", "B3D"] do
      moves = die_moves(pattern, actions)
      EnemyDefinition.new("BGBronzeOrb_" <> pattern, 19, EnemyPattern.new(die_moves: moves))
    end
  end

  defp automatons(orbs) do
    self = Target.relative(:self)
    boost = [strength(1)]

    cleanse = [
      Effect.remove_weak(self, Quantity.resource(self, :weak)),
      Effect.remove_vulnerable(self, Quantity.resource(self, :vulnerable))
    ]

    for {suffix, hp, beam, opening} <- [{"", 55, 7, boost}, {"_a10", 60, 9, boost ++ cleanse}] do
      pattern =
        EnemyPattern.new(
          setup: summon(orbs, 1, pool: "bronze_orb", placement: :left),
          script: [
            move(opening),
            move([hit([1, 1], :party)]),
            move(boost ++ cleanse),
            move([hit([beam], :party)])
          ],
          loop_start: 0
        )

      EnemyDefinition.new("BGBronzeAutomaton" <> suffix, hp, pattern)
    end
  end

  defp gremlins(basics) do
    roster =
      for key <- ["BGGremlinAngry", "BGGremlinSneaky", "BGGremlinFat", "BGGremlinWizard"],
          _copy <- 1..2,
          do: Map.fetch!(basics, key)

    team = summon(roster, 2, pool: "gremlin_team")

    rally =
      summon(roster, 2, pool: "leader_gremlins", group: "gremlins", limit: 2, placement: :left)

    teams =
      for {key, hp, damage, power} <- [
            {"BGGremlinAngry_leader", 4, 1,
             [PowerChange.new(:apply_power, Target.relative(:self), Angry.definition(), count(1))]},
            {"BGGremlinSneaky_leader", 2, 2, []}
          ] do
        pattern =
          EnemyPattern.new(
            setup: Program.sequence([team | power]),
            script: [move([hit([damage])])]
          )

        EnemyDefinition.new(key, hp, pattern)
      end

    leaders =
      for {suffix, hp, damage, extra} <- [
            {"", 30, 2, []},
            {"_a1", 35, 3, []},
            {"_a12", 40, 3, [strength(1, :all_enemies)]}
          ] do
        pattern =
          EnemyPattern.new(
            setup: rally,
            script: [
              move([hit([damage], :party), strength(1, :all_enemies), block(1, :all_enemies)]),
              move([hit([5], :party)]),
              move([rally | extra])
            ],
            loop_start: 0
          )

        EnemyDefinition.new("BGGremlinLeader" <> suffix, hp, pattern)
      end

    teams ++ leaders
  end

  defp collectors(torch) do
    summon = move([summon([torch], 2, group: "torch_heads", limit: 2, placement: :left)])
    fireball = move([hit([3], :party), strength(1, :all_enemies)])

    for {suffix, hp, sweep, burn} <- [{"", 57, 5, 2}, {"_a10", 60, 6, 3}] do
      rake = move([hit([sweep], :party)])

      curse =
        move([
          weak(2, :party),
          status(Dazed.base(), 2, :draw_top, :party),
          status(Burn.base(), burn, :discard, :party)
        ])

      EnemyDefinition.new(
        "BGTheCollector" <> suffix,
        hp,
        EnemyPattern.new(
          script: [summon, fireball, rake, curse, summon, fireball, rake],
          loop_start: 4
        )
      )
    end
  end

  defp dagger do
    self = Target.relative(:self)
    defeat = Effect.defeat_if_hp_at_most(self, Quantity.resource(self, :max_hp))
    pattern = EnemyPattern.new(script: [move([hit([2])]), move([hit([5]), defeat])])
    EnemyDefinition.new("BGSnakeDagger", 5, pattern)
  end

  defp reptomancers(dagger) do
    summon = summon([dagger], 2, group: "daggers", limit: 2, placement: :left)
    remaining = Condition.compare(:gt, Quantity.living_summons(Target.relative(:self)), count(0))

    ascension_attacks = fn amount ->
      [hit([7], :party), status(Dazed.base(), amount, :draw_top, :party)]
    end

    for {suffix, hp, first, second} <- [
          {"", 35, [hit([3, 3], :party)], [hit([7], :party)]},
          {"_a1", 40, ascension_attacks.(1), [hit([4, 4], :party), strength(1)]},
          {"_a12", 42, ascension_attacks.(2), [hit([4, 4], :party), strength(1)]}
        ] do
      pattern =
        EnemyPattern.new(
          script: [
            move([summon], next_index: 1),
            move(first, next_index: 0, branches: [{remaining, 2}]),
            move(second, next_index: 0)
          ]
        )

      EnemyDefinition.new("BGReptomancer" <> suffix, hp, pattern)
    end
  end

  defp summon(roster, amount, options),
    do: Summon.new(Target.relative(:self), roster, count(amount), options)

  defp count(n), do: Quantity.literal(:count, n)
end
