defmodule SpireSwarm.Rollout do
  @moduledoc "Deterministic solo board-game workloads shared by native and browser workers."

  alias Spire.{Actor, Catalog, Combat, Encounter, RNG, Run, RunItems, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Encounters, Maps, Relics}

  @player "player"
  @characters {:ironclad, :silent, :defect, :watcher}
  @encounters {"BGCultist", "BoardGame:Jaw Worm (Easy)", "BoardGame:2 Louse"}
  @relics ["BoardGame:BurningBlood", "BoardGame:BGTheDieRelic"]
  def tactical_case(seed, ascension \\ 0) do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {search_seed, _rng} = RNG.next53(rng)
    {_, deck} = starting = deck(SpireML.Character.combat_starter("ironclad")["cards"])
    {combat, encounter} = setup_combat(starting, scenario_seed, engine_seed, ascension)

    %{
      combat: combat,
      encounter: encounter,
      deck: deck,
      relics: @relics,
      rng: RNG.new(search_seed)
    }
  end

  def campaign_case(seed, ascension \\ 0, character \\ "all") do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {policy_seed, _} = RNG.next53(rng)
    character = campaign_character(seed, character)
    %{"cards" => cards, "max_hp" => hp} = SpireML.Character.combat_starter(to_string(character))
    run = setup_run(deck(cards), scenario_seed, engine_seed, ascension, character, hp)
    {run, RNG.new(policy_seed)}
  end

  defp campaign_character(seed, "all"), do: elem(@characters, rem(seed, tuple_size(@characters)))

  for character <- Tuple.to_list(@characters) do
    defp campaign_character(_seed, unquote(Atom.to_string(character))), do: unquote(character)
  end

  defp deck(keys) do
    catalog = Cards.all()
    base = keys |> Enum.uniq() |> Enum.map(&Map.fetch!(catalog, &1))
    definitions = Enum.uniq_by(base ++ Enum.flat_map(base, &List.wrap(&1.upgrade)), & &1.key)
    copies = Enum.with_index(keys, fn key, index -> {"starting/#{index}", key} end)

    {Catalog.new(definitions, Map.new(copies)), Enum.map(copies, &elem(&1, 0))}
  end

  defp setup_combat({catalog, deck}, scenario_seed, engine_seed, ascension) do
    rng = RNG.new(scenario_seed)
    {index, rng} = RNG.next53(rng)
    key = elem(@encounters, rem(index, tuple_size(@encounters)))
    {encounter, _pools, rng} = Encounters.prepare(key, ascension, %{}, rng)
    {deck, _rng} = RNG.shuffle(rng, deck)
    state = State.put_zones(player_state(engine_seed), @player, Zones.new(draw: deck))

    {combat, _trace} =
      encounter
      |> Encounter.combat(state, catalog, @player, relics: Enum.map(@relics, &Relics.fetch!/1))
      |> Combat.start()

    {combat, encounter}
  end

  defp setup_run({catalog, deck}, scenario_seed, engine_seed, ascension, character, hp) do
    items = RunItems.new(player_state(engine_seed, hp), @player, catalog, deck)

    Run.board_game(items, Maps.generate(scenario_seed), character,
      seed: engine_seed,
      ascension: ascension
    )
  end

  defp player_state(seed, hp \\ 10), do: State.new(%{@player => Actor.new(:player, hp, hp)}, seed)
end
