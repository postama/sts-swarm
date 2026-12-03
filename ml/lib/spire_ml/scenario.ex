defmodule SpireML.Scenario do
  @moduledoc "Pure scenario construction from a versioned recipe and an explicit seed."

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Combat,
    Die,
    Effect,
    Encounter,
    EncounterLineup,
    Program,
    Quantity
  }

  alias Spire.{RNG, Run, RunItems, RunMap, State, Target, Zones}
  alias Spire.Content.BoardGame.{Cards, Encounters, Maps, Monsters, Relics}
  alias Spire.RunMap.Room

  @player "player"
  @regions [:exordium, :city, :beyond]
  @self Target.relative(:self)
  @target Target.relative(:target)

  # The simulator catalog supplies the individual cards and relics. The loadouts
  # record printed character-board HP and the physical starter card counts.
  @combat_starters %{
    "ironclad" => {10, "R", 5, 4, ["BGBash"], "BoardGame:BurningBlood"},
    "silent" => {9, "G", 5, 5, ["BGNeutralize", "BGSurvivor"], "BGRing of the Snake"},
    "defect" => {9, "B", 4, 4, ["BGZap", "BGDualcast"], "BGCrackedCore"},
    "watcher" => {9, "W", 4, 4, ["BGEruption", "BGVigilance"], "BoardGame:BGMiracles"}
  }

  @doc "Returns the default solo combat recipe fields for a character."
  def combat_starter(character) do
    {hp, color, strikes, defends, unique, relic} = Map.fetch!(@combat_starters, character)

    %{
      "character" => character,
      "max_hp" => hp,
      "copies" => 1,
      "cards" =>
        List.duplicate("BGStrike_" <> color, strikes) ++
          List.duplicate("BGDefend_" <> color, defends) ++ unique,
      "relics" => [relic, "BoardGame:BGTheDieRelic"]
    }
  end

  def prepare(%{"mode" => "combat"} = recipe) do
    recipe =
      case recipe do
        %{"character" => character} -> Map.merge(combat_starter(character), recipe)
        _ -> recipe
      end

    if Map.has_key?(recipe, "max_hp") and
         (not is_integer(recipe["max_hp"]) or recipe["max_hp"] < 1),
       do: raise(ArgumentError, "combat max_hp must be a positive integer")

    cards = Cards.all()
    relics = Relics.all()

    %{
      recipe: recipe,
      cards: Enum.map(recipe["cards"], &Map.fetch!(cards, &1)),
      relics: Enum.map(recipe["relics"], &Map.fetch!(relics, &1)),
      lineup: Encounters.fetch!(recipe["encounter"]),
      monsters: Monsters.all(),
      pools: Encounters.pools()
    }
  end

  def prepare(%{"mode" => "run"} = recipe) do
    cards = Cards.all()
    %{recipe: recipe, cards: Enum.map(recipe["cards"], &Map.fetch!(cards, &1))}
  end

  def build(%{"mode" => _} = recipe, seed), do: recipe |> prepare() |> build(seed)

  def build(%{recipe: %{"mode" => "combat"} = recipe} = prepared, seed) do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {policy_seed, _} = RNG.next53(rng)

    {values, scenario_rng} =
      Enum.map_reduce(1..9, RNG.new(scenario_seed), fn _, rng -> RNG.random(rng) end)

    [hp, block, strength, weak, enemy_hp, enemy_block, vulnerable, amount, die] = values

    {encounter, _, scenario_rng} =
      EncounterLineup.prepare(
        prepared.lineup,
        prepared.monsters,
        prepared.pools,
        %{},
        scenario_rng
      )

    controlled? = recipe["start"] == "play"

    enemy_hps =
      Enum.map(encounter.members, fn {enemy, _row} -> 1 + trunc(enemy_hp * enemy.hp) end)

    cards = prepared.cards ++ fixture_cards(recipe, amount)
    {deck, catalog} = physical_deck(cards, recipe["copies"])
    {deck, _} = RNG.shuffle(scenario_rng, deck)
    relics = prepared.relics

    max_hp = Map.get(recipe, "max_hp", 12)
    options = if recipe["character"] == "defect", do: [orb_board: :defect], else: []

    player =
      if controlled? do
        stats = [
          energy: 3,
          block: trunc(block * 21),
          strength: trunc(strength * 3),
          weak: trunc(weak * 2)
        ]

        Actor.new(:player, 1 + trunc(hp * max_hp), max_hp, stats ++ options)
      else
        Actor.new(:player, max_hp, max_hp, options)
      end

    zones = if controlled?, do: Zones.new(hand: deck), else: Zones.new(draw: deck)
    state = State.new(%{@player => player}, engine_seed) |> State.put_zones(@player, zones)

    combat =
      if controlled? do
        face = 1 + trunc(die * 6)
        state = %{state | die: %Die{initial: face, face: face, locked: true}}

        combat =
          Encounter.combat(encounter, state, catalog, @player,
            relics: relics,
            phase: :play,
            turn: 1
          )

        state =
          Enum.zip(combat.enemy_order, enemy_hps)
          |> Enum.reduce(combat.state, fn {id, hp}, state ->
            actor = State.actor!(state, id)

            State.put_actor(state, id, %{
              actor
              | hp: hp,
                block: trunc(enemy_block * 6),
                vulnerable: trunc(vulnerable * 2)
            })
          end)

        Combat.validate!(%{combat | state: state})
      else
        encounter
        |> Encounter.combat(state, catalog, @player, relics: relics)
        |> Combat.start()
        |> elem(0)
      end

    {combat, RNG.new(policy_seed)}
  end

  def build(%{recipe: %{"mode" => "run"} = recipe, cards: cards}, seed) do
    character = :ironclad
    {seed, rng} = RNG.next53(RNG.new(seed))
    {policy_seed, rng} = RNG.next53(rng)
    {map_seed, _} = RNG.next53(rng)
    {deck, catalog} = physical_deck(cards, recipe["copies"])
    state = State.new(%{@player => Actor.new(:player, 12, 12)}, seed)
    items = RunItems.new(state, @player, catalog, deck)
    maps = run_maps(recipe, map_seed)

    run =
      Run.board_game(items, maps, character,
        seed: seed,
        act_four_unlocked: Map.get(recipe, "act_four_unlocked", false)
      )

    {run, RNG.new(policy_seed)}
  end

  defp run_maps(%{"maps" => "board_game"}, seed), do: Maps.generate(seed)

  defp run_maps(%{"map_layouts" => acts}, seed) do
    layouts =
      Map.new(@regions, fn region ->
        variants =
          acts
          |> Map.fetch!(Atom.to_string(region))
          |> Enum.map(fn %{"rooms" => rooms, "paths" => paths, "start" => start} ->
            rooms = Enum.map(rooms, fn [key, row, space] -> {key, row, map_space(space)} end)
            %{rooms: rooms, paths: Enum.map(paths, &List.to_tuple/1), start: start}
          end)

        {region, variants}
      end)

    Maps.generate(seed, layouts)
  end

  defp run_maps(%{"acts" => acts}, _seed) do
    Map.new(@regions, fn region ->
      %{"rooms" => rooms, "paths" => paths, "start" => start} =
        Map.fetch!(acts, Atom.to_string(region))

      rooms =
        Enum.map(rooms, fn [key, row, kind] ->
          %Room{key: key, row: row, kind: room_kind(kind)}
        end)

      {region, RunMap.new(rooms, Enum.map(paths, &List.to_tuple/1), start)}
    end)
  end

  defp run_maps(recipe, seed)
       when not is_map_key(recipe, "maps") and not is_map_key(recipe, "map_layouts") and
              not is_map_key(recipe, "acts"),
       do: Maps.generate(seed)

  defp map_space("dark"), do: :dark
  defp map_space("light"), do: :light
  defp map_space(kind), do: room_kind(kind)

  defp room_kind("combat"), do: :combat
  defp room_kind("elite"), do: :elite
  defp room_kind("event"), do: :event
  defp room_kind("campfire"), do: :campfire
  defp room_kind("treasure"), do: :treasure
  defp room_kind("shop"), do: :shop
  defp room_kind("boss"), do: :boss

  defp physical_deck(cards, copies) do
    instances =
      for {card, index} <- Enum.with_index(cards), copy <- 1..copies do
        {"card/#{index}/#{copy}", card.key}
      end

    {Enum.map(instances, &elem(&1, 0)),
     Catalog.new(Enum.uniq_by(cards, & &1.key), Map.new(instances))}
  end

  defp fixture_cards(%{"fixtures" => fixtures, "amounts" => [low, high]}, fraction) do
    amount = low + trunc(fraction * (high - low + 1))
    Enum.map(fixtures, &fixture_card(&1, amount))
  end

  defp fixture_cards(_, _), do: []

  defp fixture_card(kind, amount) do
    hit = Program.hits(@self, [@target], [q(:damage, amount)])
    repeated = Program.hits(@self, [@target], [q(:damage, amount)], q(:count, 2))
    block = Effect.gain_card_block(@self, q(:block, amount))
    heal = Effect.heal(@self, q(:hp, amount))
    loss = Effect.lose_hp(@self, q(:hp, amount))
    expose = Effect.apply_vulnerable(@target, q(:vulnerable, 1))

    {body, target} =
      case kind do
        "hit" -> {hit, :enemy}
        "repeat" -> {repeated, :enemy}
        "block" -> {block, :none}
        "heal" -> {heal, :none}
        "loss" -> {loss, :none}
        "hit_expose" -> {Program.sequence([hit, expose]), :enemy}
        "expose_hit" -> {Program.sequence([expose, hit]), :enemy}
        "loss_block" -> {Program.sequence([loss, block]), :none}
        "expose_repeat" -> {Program.sequence([expose, repeated]), :enemy}
        "block_loss" -> {Program.sequence([block, loss]), :none}
        "loss_heal" -> {Program.sequence([loss, heal]), :none}
        "heal_loss" -> {Program.sequence([heal, loss]), :none}
      end

    Card.new(
      "fixture/" <> kind,
      q(:energy, 1),
      if(target == :enemy, do: :attack, else: :skill),
      body,
      target: target
    )
  end

  defp q(unit, amount), do: Quantity.literal(unit, amount)
end
