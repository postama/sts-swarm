defmodule Spire.Content.BoardGame.Encounters do
  @moduledoc "Named board-game encounter lineups and threshold-based Ascension overrides."
  alias Spire.{EncounterLineup, EncounterReward, EnemyDefinition, EnemyPool}
  alias Spire.Content.BoardGame.Monsters

  @exordium [
    {"BoardGame:Easy Small Slimes",
     [{"BGSpikeSlime_S", 0, nil}, {"BGAcidSlime_M_CAL", 0, "BGExordium.summonAcidSlime"}],
     {nil, 0, [:potion]}, nil},
    {"BoardGame:Jaw Worm (Easy)", [{"BGJawWorm", 0, nil}], {nil, 1, [:potion]}, nil},
    {"BGCultist", [{"BGCultist", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:2 Louse",
     [{"BGRedLouse_S21", 0, nil}, {"BGGreenLouse_1W2", 0, "BGExordium.summonGreenLouse"}],
     {nil, 1, []}, nil},
    {"BoardGame:Cultist and SpikeSlime",
     [{"BGCultist", 0, nil}, {"BGSpikeSlime_M_2DV", 0, "BGExordium.summonSpikeSlime"}],
     {nil, 1, [:potion]}, nil},
    {"BoardGame:Cultist and Louse",
     [{"BGCultist", 0, nil}, {"BGGreenLouse_1W2", 0, "BGExordium.summonGreenLouse"}],
     {nil, 1, []}, nil},
    {"BoardGame:Fungi Beasts", [{"BGFungiBeast_21S", 0, nil}, {"BGFungiBeast_S21", 0, nil}],
     {nil, 1, [:potion]}, nil},
    {"BoardGame:Slime Trio",
     [
       {"BGSpikeSlime_S", 0, nil},
       {"BGAcidSlime_M_CAL", 0, "BGExordium.summonAcidSlime"},
       {"BGSpikeSlime_M_2DV", 0, "BGExordium.summonSpikeSlime"}
     ], {nil, 1, []}, nil},
    {"BoardGame:3 Louse (Hard)",
     [
       {"BGRedLouse_hard_S22", 0, nil},
       {"BGGreenLouse_1W2", 0, "BGExordium.summonGreenLouse"},
       {"BGRedLouse_21S", 0, nil}
     ], {nil, 1, []}, nil},
    {"BoardGame:Large Slime", [{"BGAcidSlime_L", 0, nil}], {nil, 1, [:potion]}, nil},
    {"BoardGame:Sneaky Gremlin Team", [{"BGGremlinSneaky_leader", 0, nil}], {nil, 1, [:potion]},
     nil},
    {"BoardGame:Angry Gremlin Team", [{"BGGremlinAngry_leader", 0, nil}], {nil, 2, []}, nil},
    {"BoardGame:Blue Slaver", [{"BGBlueSlaver_W3D", 0, nil}], {nil, 2, []}, nil},
    {"BoardGame:Red Slaver", [{"BGRedSlaver", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:Jaw Worm (Medium)", [{"BGJawWorm_d1", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:Looter", [{"BGLooter", 0, nil}], {nil, 0, [:potion]}, nil},
    {"BoardGame:A7 Jaw Worm and Spike Slime",
     [{"BGJawWorm_d3", 0, nil}, {"BGSpikeSlime_M_2DV", 0, "BGExordium.summonSpikeSlime"}],
     {nil, 1, []}, nil},
    {"BoardGame:A7 Looter and Acid Slime",
     [{"BGLooter_a7", 0, nil}, {"BGAcidSlime_M_CAL", 0, "BGExordium.summonAcidSlime"}],
     {nil, 0, [:potion]}, nil},
    {"BoardGame:Gremlin Nob", [{"BGGremlinNob", 0, nil}], {nil, 2, [:relic]}, nil},
    {"BoardGame:Lagavulin", [{"BGLagavulin", 0, nil}], {nil, 2, [:relic]}, nil},
    {"BoardGame:3 Sentries",
     [{"BGSentry_3D", 0, nil}, {"BGSentry_D3", 0, nil}, {"BGSentry_2D", 0, nil}],
     {nil, 2, [:relic]}, nil},
    {"BoardGame:TheGuardian", [{"BGTheGuardian", 0, nil}], {"The Guardian", 3, []}, 0},
    {"BoardGame:Hexaghost", [{"BGHexaghost", 0, nil}], {"Hexaghost", 3, []}, 0},
    {"BoardGame:SlimeBoss", [{"BGSlimeBoss", 0, nil}], {"Slime Boss", 3, []}, 0}
  ]
  @city [
    {"BoardGame:Snecko", [{"BGSnecko", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:SnakePlant", [{"BGSnakePlant", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:3 Byrds",
     [
       {"BGByrd_1S3_5", 0, nil},
       {"BGByrd_S13_4", 0, "BGTheCity.summonByrd"},
       {"BGByrd_S13_4", 0, "BGTheCity.summonByrd"}
     ], {nil, 1, []}, nil},
    {"BoardGame:3 Cultists",
     [{"BGCultist", 0, nil}, {"BGCultist", 0, nil}, {"BGCultist", 0, nil}], {nil, 2, []}, nil},
    {"BoardGame:Chosen and Cultist", [{"BGChosen", 0, nil}, {"BGCultist", 0, nil}],
     {nil, 1, [:potion]}, nil},
    {"BoardGame:Chosen and Byrd",
     [{"BGChosen_hp16", 0, nil}, {"BGByrd_S13_4", 0, "BGTheCity.summonByrd"}], {nil, 2, []}, nil},
    {"BoardGame:Looter (Hard)", [{"BGLooter_hard", 0, nil}, {"BGMugger", 0, nil}],
     {nil, 0, [:potion]}, nil},
    {"BoardGame:Another Looter (Hard)", [{"BGLooter_hard", 0, nil}, {"BGMugger", 0, nil}],
     {nil, 0, [:potion]}, nil},
    {"BoardGame:Centurion A",
     [{"BGCenturion_B3", 0, nil}, {"BGHealer_H2S", 0, "BGTheCity.summonHealer"}], {nil, 1, []},
     nil},
    {"BoardGame:Centurion B",
     [{"BGCenturion_3B", 0, nil}, {"BGHealer_H2S", 0, "BGTheCity.summonHealer"}],
     {nil, 1, [:potion]}, nil},
    {"BoardGame:Shelled Parasite", [{"BGShelledParasite", 0, nil}], {nil, 0, [:potion]}, nil},
    {"BoardGame:SphericGuardian", [{"BGSphericGuardian", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:A7 Shelled Parasite and Fungi Beast",
     [{"BGShelledParasite_a7", 0, nil}, {"BGFungiBeast_s2!", 0, nil}], {nil, 0, [:potion]}, nil},
    {"BoardGame:A7 Spheric Guardian and Sentry A",
     [{"BGSphericGuardian", 0, nil}, {"BGSentry_D3", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:Book of Stabbing", [{"BGBookOfStabbing", 0, nil}], {nil, 2, [:relic]}, nil},
    {"BoardGame:Gremlin Leader", [{"BGGremlinLeader", 0, nil}], {nil, 2, [:relic]}, nil},
    {"BoardGame:Taskmaster",
     [{"BGBlueSlaver_W2d", 0, nil}, {"BGSlaverBoss", 0, nil}, {"BGRedSlaver", 0, nil}],
     {nil, 2, [:relic]}, nil},
    {"BoardGame:Automaton", [{"BGBronzeAutomaton", 0, nil}], {"Automaton", 3, []}, 0},
    {"BoardGame:Collector", [{"BGTheCollector", 0, nil}], {"Collector", 3, []}, 0},
    {"BoardGame:Champ", [{"BGChamp", 0, nil}], {"Champ", 3, []}, 0}
  ]
  @beyond [
    {"BoardGame:Jaw Worms (Hard)",
     [{"BGJawWorm_d2_SDA", 0, nil}, {"BGJawWorm_d2_DAS", 0, nil}, {"BGJawWorm_d2_ASD", 0, nil}],
     {nil, 2, []}, nil},
    {"BoardGame:Spire Growth", [{"BGSerpent", 0, nil}], {nil, 1, [:potion]}, nil},
    {"BoardGame:Orb Walker v2.3", [{"BGOrb Walker_23", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:Orb Walker v3.2", [{"BGOrb Walker_32", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:Transient", [{"BGTransient", 0, nil}], {nil, 2, []}, nil},
    {"BoardGame:Maw", [{"BGMaw", 0, nil}], {nil, 1, []}, nil},
    {"BoardGame:Writhing Mass", [{"BGWrithingMass", 0, nil}], {nil, 0, [:potion]}, nil},
    {"BoardGame:3 Darklings",
     [{"BGDarkling_2S3", 0, nil}, {"BGDarkling_32S", 0, nil}, {"BGDarkling_S32", 0, nil}],
     {nil, 0, [:potion]}, nil},
    {"BoardGame:Exploder and Friends",
     [
       {"BGExploder", 0, nil},
       {"BGRepulsor_3D", 0, nil},
       {"BGSpiker_2T", 0, "BGTheBeyond.summonSpiker"}
     ], {nil, 1, []}, nil},
    {"BoardGame:Repulsor and Friends",
     [
       {"BGRepulsor_D3", 0, nil},
       {"BGExploder", 0, nil},
       {"BGSpiker_2T", 0, "BGTheBeyond.summonSpiker"}
     ], {nil, 0, [:potion]}, nil},
    {"BoardGame:A7 Exploder and Friends",
     [
       {"BGExploder", 0, nil},
       {"BGRepulsor_3D", 0, nil},
       {"BGSpiker_2T", 0, "BGTheBeyond.summonSpiker"},
       {"BGSpiker_2T", 0, "BGTheBeyond.summonSpiker"}
     ], {nil, 1, []}, nil},
    {"BoardGame:A7 Repulsor and Friends",
     [{"BGRepulsor_D3", 0, nil}, {"BGExploder", 0, nil}, {"BGSphericGuardian", 0, nil}],
     {nil, 0, [:potion]}, nil},
    {"BoardGame:Giant Head", [{"BGGiantHead", 0, nil}], {nil, 3, [:relic]}, nil},
    {"BoardGame:Nemesis", [{"BGNemesis", 0, nil}], {nil, 3, [:relic]}, nil},
    {"BoardGame:Reptomancer", [{"BGReptomancer", 0, nil}], {nil, 3, [:relic]}, nil},
    {"BoardGame:Awakened One",
     [{"BGCultist", 0, nil}, {"BGCultist", 0, nil}, {"BGAwakenedOne", 0, nil}],
     {"Awakened One", 0, []}, 2},
    {"BoardGame:Time Eater", [{"BGTimeEater", 0, nil}], {"Time Eater", 0, []}, 0},
    {"BoardGame:Donu and Deca", [{"BGDeca", 0, nil}, {"BGDonu", 0, nil}],
     {"Donu and Deca", 0, []}, [0, 1]}
  ]
  @ending [
    {"BoardGame:Shield and Spear", [{"BGSpireSpear", 0, nil}, {"BGSpireShield", 1, nil}],
     {nil, 0, [:relic]}, nil},
    {"BoardGame:The Heart", [{"BGCorruptHeart", 0, nil}], {"The Heart", 0, []}, 0}
  ]
  @thresholds %{
    "BoardGame:3 Sentries" => [
      {12, [{2, "BGSentry_2D_a12"}]},
      {1, [{2, "BGSentry_2D_a1"}]}
    ],
    "BoardGame:Gremlin Nob" => [{12, [{0, "BGGremlinNob_a12"}]}, {1, [{0, "BGGremlinNob_a1"}]}],
    "BoardGame:Lagavulin" => [{12, [{0, "BGLagavulin_a12"}]}, {1, [{0, "BGLagavulin_a1"}]}],
    "BoardGame:Book of Stabbing" => [
      {12, [{0, "BGBookOfStabbing_a12"}]},
      {1, [{0, "BGBookOfStabbing_a1"}]}
    ],
    "BoardGame:Gremlin Leader" => [
      {12, [{0, "BGGremlinLeader_a12"}]},
      {1, [{0, "BGGremlinLeader_a1"}]}
    ],
    "BoardGame:Giant Head" => [{12, [{0, "BGGiantHead_a12"}]}, {1, [{0, "BGGiantHead_a1"}]}],
    "BoardGame:Nemesis" => [{12, [{0, "BGNemesis_a12"}]}, {1, [{0, "BGNemesis_a1"}]}],
    "BoardGame:Reptomancer" => [{12, [{0, "BGReptomancer_a12"}]}, {1, [{0, "BGReptomancer_a1"}]}],
    "BoardGame:Large Slime" => [{7, [{0, "BGAcidSlime_L_a7"}]}],
    "BoardGame:Maw" => [{7, [{0, "BGMaw_a7"}]}],
    "BoardGame:Taskmaster" => [
      {12, [{1, "BGSlaverBoss_a12"}]},
      {2, [{1, "BGSlaverBoss_a2"}]},
      {1, [{1, "BGSlaverBoss_a1"}]}
    ],
    "BoardGame:Automaton" => [
      {10, [{0, "BGBronzeAutomaton_a10"}]}
    ],
    "BoardGame:Awakened One" => [
      {10, [{2, "BGAwakenedOne_a10"}]}
    ],
    "BoardGame:Champ" => [
      {10, [{0, "BGChamp_a10"}]}
    ],
    "BoardGame:Collector" => [
      {10, [{0, "BGTheCollector_a10"}]}
    ],
    "BoardGame:Donu and Deca" => [
      {10, [{0, "BGDeca_a10"}, {1, "BGDonu_a10"}]}
    ],
    "BoardGame:Hexaghost" => [
      {10, [{0, "BGHexaghost_a10"}]}
    ],
    "BoardGame:SlimeBoss" => [
      {10, [{0, "BGSlimeBoss_a10"}]}
    ],
    "BoardGame:SnakePlant" => [
      {7, [{0, "BGSnakePlant_A7"}]}
    ],
    "BoardGame:The Heart" => [
      {11, [{0, "BGCorruptHeart_a11"}]}
    ],
    "BoardGame:TheGuardian" => [
      {10, [{0, "BGTheGuardian_a10"}]}
    ],
    "BoardGame:Time Eater" => [
      {10, [{0, "BGTimeEater_a10"}]}
    ]
  }
  @pools [
    {"BGExordium.summonAcidSlime",
     ["BGAcidSlime_M_CAL", "BGAcidSlime_M_LCA", "BGAcidSlime_M_ALC", "BGAcidSlime_M_LAC"]},
    {"BGExordium.summonGreenLouse", ["BGGreenLouse_1W2", "BGGreenLouse_21W"]},
    {"BGExordium.summonSpikeSlime",
     ["BGSpikeSlime_M_2DV", "BGSpikeSlime_M_V2D", "BGSpikeSlime_M_DV2", "BGSpikeSlime_M_VD2"]},
    {"BGTheBeyond.summonSpiker", ["BGSpiker_2T", "BGSpiker_T2"]},
    {"BGTheCity.summonByrd", ["BGByrd_S13_4", "BGByrd_S31_4", "BGByrd_31S_4"]},
    {"BGTheCity.summonHealer", ["BGHealer_H2S", "BGHealer_2SH"]}
  ]

  @base Map.new(@exordium ++ @city ++ @beyond ++ @ending, fn {key, slots, reward, boss} ->
          {key, {slots, reward, boss}}
        end)

  def keys, do: Map.keys(@base) |> Enum.sort()

  def generated_combinations do
    for key <- Enum.sort(Map.keys(@thresholds)), level <- 0..20, do: {key, level}
  end

  def fetch!(key, ascension \\ 0)

  def fetch!(key, ascension) when is_integer(ascension) and ascension in 0..20 do
    {slots, {reward_key, gold, flags}, boss} = Map.fetch!(@base, key)
    thresholds = Map.get(@thresholds, key, [])
    {_level, changes} = Enum.find(thresholds, {0, []}, fn {level, _} -> level <= ascension end)

    slots =
      Enum.reduce(changes, slots, fn {index, variant}, slots ->
        List.update_at(slots, index, fn {_base, row, pool} -> {variant, row, pool} end)
      end)

    reward =
      struct!(
        EncounterReward,
        [key: reward_key || key, gold: gold] ++ Enum.map(flags, &{&1, true})
      )

    %EncounterLineup{key: key, slots: slots, reward: reward, bosses: List.wrap(boss), ascension: ascension}
  end

  def pools, do: Map.new(@pools, fn {key, variants} -> {key, EnemyPool.new(key, variants)} end)

  def observe_boss(key, ascension) do
    lineup = fetch!(key, ascension)
    monsters = Monsters.all()
    reward = EncounterReward.for_combat(lineup.reward, lineup.bosses, ascension)

    %{
      key: key,
      reward: EncounterReward.mechanics(reward),
      members:
        for {{monster, row, nil}, index} <- Enum.with_index(lineup.slots) do
          %{
            row: row,
            boss: index in lineup.bosses,
            definition: monsters |> Map.fetch!(monster) |> EnemyDefinition.mechanics()
          }
        end
    }
  end

  def prepare(key, ascension, remaining, rng) do
    key
    |> fetch!(ascension)
    |> EncounterLineup.prepare(Monsters.all(), pools(), remaining, rng)
  end
end
