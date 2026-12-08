defmodule Spire.RunEncounterDeck do
  @moduledoc "Physical solo encounter and boss pools by Act."
  alias Spire.RNG

  @exordium %{
    weak: [
      "BoardGame:Easy Small Slimes",
      "BoardGame:Jaw Worm (Easy)",
      "BGCultist",
      "BoardGame:2 Louse"
    ],
    strong: [
      "BoardGame:Cultist and SpikeSlime",
      "BoardGame:Cultist and Louse",
      "BoardGame:Fungi Beasts",
      "BoardGame:Slime Trio",
      "BoardGame:3 Louse (Hard)",
      "BoardGame:Large Slime",
      "BoardGame:Sneaky Gremlin Team",
      "BoardGame:Angry Gremlin Team",
      "BoardGame:Blue Slaver",
      "BoardGame:Red Slaver"
    ],
    low: ["BoardGame:Jaw Worm (Medium)", "BoardGame:Looter"],
    high: ["BoardGame:A7 Jaw Worm and Spike Slime", "BoardGame:A7 Looter and Acid Slime"],
    elite: ["BoardGame:Gremlin Nob", "BoardGame:Lagavulin", "BoardGame:3 Sentries"],
    boss: ["BoardGame:TheGuardian", "BoardGame:Hexaghost", "BoardGame:SlimeBoss"]
  }
  @city %{
    weak: [],
    strong: [
      "BoardGame:Snecko",
      "BoardGame:SnakePlant",
      "BoardGame:3 Byrds",
      "BoardGame:3 Cultists",
      "BoardGame:Chosen and Cultist",
      "BoardGame:Chosen and Byrd",
      "BoardGame:Looter (Hard)",
      "BoardGame:Another Looter (Hard)",
      "BoardGame:Centurion A",
      "BoardGame:Centurion B"
    ],
    low: ["BoardGame:Shelled Parasite", "BoardGame:SphericGuardian"],
    high: [
      "BoardGame:A7 Shelled Parasite and Fungi Beast",
      "BoardGame:A7 Spheric Guardian and Sentry A"
    ],
    elite: ["BoardGame:Book of Stabbing", "BoardGame:Gremlin Leader", "BoardGame:Taskmaster"],
    boss: ["BoardGame:Automaton", "BoardGame:Collector", "BoardGame:Champ"]
  }
  @beyond %{
    weak: [],
    strong: [
      "BoardGame:Jaw Worms (Hard)",
      "BoardGame:Spire Growth",
      "BoardGame:Orb Walker v2.3",
      "BoardGame:Orb Walker v3.2",
      "BoardGame:Transient",
      "BoardGame:Maw",
      "BoardGame:Writhing Mass",
      "BoardGame:3 Darklings"
    ],
    low: ["BoardGame:Exploder and Friends", "BoardGame:Repulsor and Friends"],
    high: ["BoardGame:A7 Exploder and Friends", "BoardGame:A7 Repulsor and Friends"],
    elite: ["BoardGame:Giant Head", "BoardGame:Nemesis", "BoardGame:Reptomancer"],
    boss: ["BoardGame:Awakened One", "BoardGame:Time Eater", "BoardGame:Donu and Deca"]
  }

  def deal(:ending, ascension, rng) do
    guardians = if ascension >= 11, do: ["BoardGame:Shield and Spear"], else: []
    {%{combat: [], elite: guardians, boss: ["BoardGame:The Heart"]}, rng}
  end

  def deal(region, ascension, rng) do
    pool = pool(region)
    {first, rng} = RNG.shuffle(rng, pool.weak)
    extra = if ascension >= 7, do: pool.high, else: pool.low
    {combat, rng} = RNG.shuffle(rng, pool.strong ++ extra)
    {elite, rng} = RNG.shuffle(rng, pool.elite)
    {boss, rng} = RNG.shuffle(rng, pool.boss)
    {%{first: first, combat: combat, elite: elite, boss: boss}, rng}
  end

  @doc false
  def pools, do: %{exordium: @exordium, city: @city, beyond: @beyond}

  defp pool(:exordium), do: @exordium
  defp pool(:city), do: @city
  defp pool(:beyond), do: @beyond
end
