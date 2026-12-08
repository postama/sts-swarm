defmodule Spire.CombatItemReplayTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, Catalog, Codec, Combat, Die, PotionInventory, Program, Quantity}
  alias Spire.{State, Zones}
  alias Spire.Content.BoardGame.{Potions, Relics}

  @fixture __DIR__ |> Path.join("fixtures/combat_items.json") |> File.read!() |> :json.decode()

  for {scenario, index} <- Enum.with_index(@fixture["potions"]) do
    @scenario scenario
    test "#{scenario["potion"]} matches the reference transition (#{index})" do
      combat = combat(@scenario["before"])
      assert {:use_potion, 0} in Combat.legal_actions(combat)
      {used, _} = Combat.step(combat, {:use_potion, 0})

      assert Codec.decode_combat(Codec.encode_combat(used)) == used

      final =
        case Combat.legal_actions(used) do
          [{:choose_enemy, "e"} = action] -> used |> Combat.step(action) |> elem(0)
          _ -> used
        end

      assert snapshot(final.state) == @scenario["after"]
      refute {:use_potion, 0} in Combat.legal_actions(final)
    end
  end

  for {scenario, index} <- Enum.with_index(@fixture["relics"]) do
    @scenario scenario
    test "#{scenario["relic"]} matches the Python trigger transition (#{index})" do
      combat = combat(@scenario["before"])
      state = Spire.Relic.install(combat.state, "p", Relics.fetch!(@scenario["relic"]))
      type = String.to_existing_atom(@scenario["event"])
      amount = if type == :die_locked, do: @scenario["face"], else: 1
      event = Spire.Event.new(type, "p", Quantity.literal(Spire.Event.unit(type), amount))

      final =
        Enum.reduce(1..@scenario["repeats"], state, fn _, state ->
          state = Spire.Reactions.record(state, event)

          Enum.reduce(Spire.Reactions.available(state), state, fn id, state ->
            {state, _} =
              Spire.Reactions.resolve(state, id, catalog: combat.catalog, combat: false)

            case Spire.Choices.available(state) do
              ["e"] ->
                Spire.Choices.resolve(state, "e", catalog: combat.catalog, combat: false)
                |> elem(0)

              [] ->
                state
            end
          end)
        end)

      final =
        if @scenario["relic"] == "BGRed Skull" do
          item_key = Spire.PowerChange.item_key(:relic, "BGRed Skull")

          {activated, _} =
            Spire.ActivePower.activate(final, "p", item_key,
              catalog: combat.catalog,
              timing: :activate_item
            )

          activated
        else
          final
        end

      assert snapshot(final) == @scenario["after"]
    end
  end

  test "a potion reserves one replay per eligible card and keeps the remaining charge" do
    for {key, kind} <- [{"BGAttackPotion", :attack}, {"BGSkillPotion", :skill}] do
      combat = item_combat([key, key], kind: kind, hand: ~w(a b))
      {combat, _} = Combat.step(combat, {:use_potion, 0})
      {combat, _} = Combat.step(combat, {:use_potion, 0})

      assert [{_, %{stacks: 2}}] = Spire.PowerChange.sources(combat.state, "p")
      {combat, trace} = Combat.step(combat, {:play, Spire.Action.play_card("a")})
      assert Enum.count(trace, &(&1.op == :replay_grant_reserved)) == 1
      assert [{_, %{stacks: 1}}] = Spire.PowerChange.sources(combat.state, "p")
      {combat, trace} = Combat.step(combat, {:play, Spire.Action.play_card("b")})
      assert Enum.count(trace, &(&1.op == :replay_grant_reserved)) == 1
      assert Spire.PowerChange.sources(combat.state, "p") == []
    end
  end

  test "Elixir and Liquid Memories share physical selection and movement" do
    combat = item_combat(["BGElixirPotion", "BGLiquidMemories"], hand: ~w(a b), discard: ~w(c d))
    {combat, _} = Combat.step(combat, {:use_potion, 0})
    {combat, _} = Combat.step(combat, {:choose_cards, ~w(a b)})
    assert State.zones!(combat.state, "p").exhaust == ~w(a b)

    {combat, _} = Combat.step(combat, {:use_potion, 0})
    {combat, _} = Combat.step(combat, {:choose_cards, ["d"]})
    assert State.zones!(combat.state, "p").hand == ["d"]
    assert State.zones!(combat.state, "p").discard == ["c"]
    assert State.zones!(combat.state, "p").free_grants == ["d"]
  end

  test "Snecko Oil draws before placing available physical Dazes" do
    combat = item_combat(["BGSneckoOil"], draw: ~w(a b c d), supply: ~w(daze-a daze-b))
    assert Combat.preview(combat, {:use_potion, 0}).status == :requires_chance
    {combat, _} = Combat.step(combat, {:use_potion, 0})
    zones = State.zones!(combat.state, "p")
    assert zones.hand == ~w(d c b a)
    assert Enum.sort(zones.draw) == ~w(daze-a daze-b)
    assert zones.supply == []
  end

  test "Fairy is consumed only by lethal loss that passes Ghost in a Jar" do
    combat = item_combat(["BGFairyPotion", "BGGhostInAJar"])
    refute {:use_potion, 0} in Combat.legal_actions(combat)
    # Lose HP and heal it back before applying the potion.
    {state, _} =
      Spire.Resolver.resolve(combat.state, Spire.Effect.lose_hp("p", Quantity.literal(:hp, 1)))

    {state, _} = Spire.Resolver.resolve(state, Spire.Effect.heal("p", Quantity.literal(:hp, 1)))
    {combat, _} = Combat.step(%{combat | state: state}, {:use_potion, 1})

    {state, _} =
      Spire.Resolver.resolve(combat.state, Spire.Effect.lose_hp("p", Quantity.literal(:hp, 9)))

    assert State.actor!(state, "p").hp == 4
    assert Enum.map(PotionInventory.get(state, "p").items, & &1.key) == ["BGFairyPotion"]
  end

  test "Explosive Potion applies one row choice including its members" do
    combat = item_combat(["BGExplosive Potion"])
    state = combat.state

    actors =
      Map.merge(state.actors, %{
        "f" => Actor.new(:enemy, 12, 12),
        "g" => Actor.new(:enemy, 12, 12)
      })

    layout = %Spire.EnemyLayout{rows: %{"e" => 1, "f" => 1, "g" => 2}}
    state = %{state | actors: actors, enemy_layout: layout}
    rules = Map.new(~w(e f g), &{&1, Program.sequence([])})
    combat = Combat.new(state, combat.catalog, "p", ~w(e f g), rules, phase: :play, turn: 1)

    {combat, _} = Combat.step(combat, {:use_potion, 0})
    assert Combat.legal_actions(combat) == [{:choose_enemy, "e"}, {:choose_enemy, "g"}]
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})
    assert Enum.map(~w(e f g), &State.actor!(combat.state, &1).hp) == [10, 10, 12]
  end

  test "Steroid Potion removes only the Strength it actually granted" do
    combat = item_combat(["BGSteroidPotion"], strength: 7)
    {combat, _} = Combat.step(combat, {:use_potion, 0})
    assert State.actor!(combat.state, "p").strength == 8
    {combat, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert State.actor!(combat.state, "p").strength == 7
  end

  test "Cunning Potion resolves a reaction between its independent Attacks" do
    combat = item_combat(["BGCunningPotion"])
    defense = Spire.Effect.gain_block("e", Quantity.literal(:block, 2))
    trigger = Spire.Trigger.new(:damage_hp_lost, defense, actor: "e", max_per_combat: 1)
    state = Spire.Reactions.register(combat.state, "defense", trigger)

    {combat, _} = Combat.step(%{combat | state: state}, {:use_potion, 0})
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})

    assert State.actor!(combat.state, "e").hp == 11
    assert State.actor!(combat.state, "e").block == 0
    assert Spire.TurnStats.get(combat.state, "p").attacks_played == 3
    assert Spire.TurnStats.get(combat.state, "p").cards_played == 0
    assert Spire.Shivs.count(combat.state, "p") == 0
  end

  test "Gambler's Brew uses the pre-lock window and consumes the chosen copy on commitment" do
    combat = item_combat(["BGGamblersBrew", "BGEnergy Potion", "BGGamblersBrew"])
    fresh = Combat.new(combat.state, combat.catalog, "p", ["e"], %{"e" => Program.sequence([])})
    {ready, _} = Combat.start(fresh)
    assert ready.phase == :die_modify

    face = Enum.find(1..6, &(&1 != ready.state.die.initial))
    action = {:die_control, "@potion-die/2", face}
    {selected, _} = Combat.step(ready, action)
    assert Codec.decode_combat(Codec.encode_combat(selected)) == selected
    assert length(PotionInventory.get(selected.state, "p").items) == 3

    {declined, _} = Combat.step(ready, :lock_die)
    assert length(PotionInventory.get(declined.state, "p").items) == 3

    {accepted, _} = Combat.step(selected, :lock_die)
    assert accepted.state.die.face == face
    assert accepted.state.die_controls == %{}

    assert Enum.map(PotionInventory.get(accepted.state, "p").items, & &1.key) ==
             ["BGGamblersBrew", "BGEnergy Potion"]
  end

  test "Distilled Chaos offers only its drawn copies and chooses again after each play" do
    combat = item_combat(["BGDistilledChaos"], draw: ~w(b c d), hand: ["a"])
    assert Combat.preview(combat, {:use_potion, 0}).status == :requires_chance
    {combat, _} = Combat.step(combat, {:use_potion, 0})

    assert Combat.legal_actions(combat) == [
             {:choose_option, 0},
             {:choose_option, 1},
             {:choose_option, 2}
           ]

    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat

    {combat, trace} = Combat.step(combat, {:choose_option, 1})
    assert Enum.any?(trace, &match?(%{op: :card_started, card: "c", mode: :free}, &1))
    assert Combat.legal_actions(combat) == [{:choose_option, 0}, {:choose_option, 1}]
    {combat, _} = Combat.step(combat, {:choose_option, 1})
    zones = State.zones!(combat.state, "p")
    assert zones.hand == ["a"]
    assert zones.discard == ~w(c b d)
    assert State.actor!(combat.state, "p").energy == 0
  end

  test "all frozen item definitions round-trip at the current development schema" do
    frozen =
      __DIR__
      |> Path.join("fixtures/catalog_keys.json")
      |> File.read!()
      |> :json.decode()

    relics = Relics.all()
    assert Enum.sort(Map.keys(relics)) == frozen["catalog"]["relics"]
    assert Enum.count(relics, fn {_, relic} -> relic.inventory_marker end) == 3

    for relic <- Map.values(relics),
        do: assert(Codec.decode_relic(Codec.encode_relic(relic)) == relic)

    for potion <- Map.values(Potions.all()),
        do: assert(Codec.decode_potion(Codec.encode_potion(potion)) == potion)

    assert Codec.schema_version() == 1
  end

  test "physical item decks match Python seeds independently of combat RNG" do
    for scenario <- @fixture["decks"] do
      seed = scenario["seed"]
      assert Enum.map(Potions.shuffled_deck(seed), & &1.key) == scenario["potions"]
      assert Enum.map(Relics.shuffled_deck(:shared, seed), & &1.key) == scenario["relics"]
      assert Enum.map(Relics.shuffled_deck(:boss, seed), & &1.key) == scenario["boss"]
    end
  end

  test "the potion catalog matches the frozen inventory and Entropic Brew reveals two copies" do
    frozen =
      __DIR__
      |> Path.join("fixtures/catalog_keys.json")
      |> File.read!()
      |> :json.decode()

    assert Enum.sort(Map.keys(Potions.all())) == frozen["catalog"]["potions"]
    assert length(Potions.shuffled_deck(42)) == 29

    brew = Potions.fetch!("BGEntropicBrew")
    deck = Potions.shuffled_deck(42, [brew])
    assert length(deck) == 28
    refute brew in deck

    combat = item_combat([brew.key])
    state = PotionInventory.put_deck(combat.state, deck)
    {combat, _} = Combat.step(%{combat | state: state}, {:use_potion, 0})
    assert PotionInventory.offers(combat.state, "p") == Enum.take(deck, 2)
    assert combat.state.potion_deck == Enum.drop(deck, 2) ++ [brew]
  end

  test "Incense Burner and Necronomicon install shared consumable Powers on their faces" do
    for {key, face, power} <- [
          {"BGIncense Burner", 6, "BGIntangible"},
          {"BGNecronomicon", 1, "BGDouble Attack"}
        ] do
      combat = item_combat([])
      state = Spire.Relic.install(combat.state, "p", Relics.fetch!(key))
      event = Spire.Event.new(:die_locked, "p", Quantity.literal(:die_face, face))
      state = Spire.Reactions.record(state, event)
      [id] = Spire.Reactions.available(state)
      {state, _} = Spire.Reactions.resolve(state, id, catalog: combat.catalog)
      assert state.powers["p"][power].stacks == 1
    end
  end

  test "Snecko Eye can place a Daze only from available physical copies" do
    combat = item_combat([], supply: ["daze-a"])
    state = Spire.Relic.install(combat.state, "p", Relics.fetch!("BGSnecko Eye"))

    state =
      Spire.Reactions.record(
        state,
        Spire.Event.new(:die_locked, "p", Quantity.literal(:die_face, 6))
      )

    [id] = Spire.Reactions.available(state)
    {state, _} = Spire.Reactions.resolve(state, id, catalog: combat.catalog)
    assert State.zones!(state, "p").draw == ["daze-a"]
    assert State.zones!(state, "p").supply == []
  end

  test "HP loss and a completed Power unlock their matching relics" do
    puzzle = "BGCentennialPuzzle"
    clay = "BGSelf Forming Clay"
    hand = "BGMummified Hand"
    combat = item_combat([], relics: [puzzle, clay, hand], draw: ~w(a b c d))
    Enum.each([puzzle, clay, hand], &refute(relic_action(&1) in Combat.legal_actions(combat)))

    {state, _} =
      Spire.Resolver.resolve(combat.state, Spire.Effect.lose_hp("p", Quantity.literal(:hp, 1)))

    combat = %{combat | state: state}
    assert Combat.preview(combat, relic_action(puzzle)).status == :requires_chance
    {combat, _} = Combat.step(combat, relic_action(puzzle))
    assert length(State.zones!(combat.state, "p").hand) == 3
    {combat, _} = Combat.step(combat, relic_action(clay))
    assert State.actor!(combat.state, "p").block == 3

    state =
      Spire.Reactions.record(
        combat.state,
        Spire.Event.new(:power_played, "p", Quantity.literal(:count, 1))
      )

    {combat, _} = Combat.step(%{combat | state: state}, relic_action(hand))
    assert State.actor!(combat.state, "p").energy == 2
    Enum.each([puzzle, clay, hand], &refute(relic_action(&1) in Combat.legal_actions(combat)))
  end

  test "optional relic selections use shared Exhaust, Retain and Scry choices" do
    candle = "BGBlue Candle"
    pyramid = "BGRunic Pyramid"
    eye = "BGGoldenEye"
    combat = item_combat([], relics: [candle, pyramid, eye], hand: ~w(a b c), draw: ["d"])
    {combat, _} = Combat.step(combat, relic_action(candle))
    {combat, _} = Combat.step(combat, {:choose_cards, ["a"]})
    assert State.zones!(combat.state, "p").exhaust == ["a"]

    {combat, _} = Combat.step(combat, relic_action(eye))
    assert {:choose_scry_discards, ["d"]} in Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:choose_scry_discards, []})

    {combat, _} = Combat.step(combat, relic_action(pyramid))
    {combat, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    {combat, _} = Combat.step(combat, {:choose_cards, ["b"]})
    assert State.zones!(combat.state, "p").hand == ["b", "c"]
    assert Combat.legal_actions(combat) == [{:discard, "c"}]
  end

  test "Holy Water, Dead Branch, Ninja Scroll and Ice Cream retain their own usage and resources" do
    water = "BGHolyWater"
    branch = "BGDead Branch"
    scroll = "BGNinjaScroll"

    combat =
      item_combat([],
        relics: [water, branch, scroll, "BGIce Cream"],
        exhaust: ["a"],
        draw: ~w(b c)
      )

    {combat, _} = Combat.step(combat, relic_action(water))
    {combat, _} = Combat.step(combat, relic_action(water))
    refute relic_action(water) in Combat.legal_actions(combat)

    {combat, _} = Combat.step(combat, relic_action(branch))
    assert State.zones!(combat.state, "p").hand == ["c"]

    {combat, _} = Combat.step(combat, relic_action(scroll))
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})
    assert State.actor!(combat.state, "e").hp == 10

    {combat, _} = Combat.step(combat, :end_turn)
    {combat, _} = Combat.step(combat, {:discard, "c"})
    assert State.actor!(combat.state, "p").energy == 5
  end

  test "Cracked Core and Mutagenic Strength share the first combat timing window" do
    combat = item_combat([], relics: ["BGCrackedCore", "BGMutagenicStrength"], draw: ["a"])
    player = Actor.new(:player, 4, 12, orb_board: :defect)

    combat =
      Combat.new(State.put_actor(combat.state, "p", player), combat.catalog, "p", ["e"], %{
        "e" => Program.sequence([])
      })

    {combat, _} = Combat.start(combat)
    assert State.zones!(combat.state, "p").hand == ["a"]
    assert State.actor!(combat.state, "p").orbs == []
    assert length(Combat.legal_actions(combat)) == 2

    combat =
      Enum.reduce(Combat.legal_actions(combat), combat, fn action, state ->
        Combat.step(state, action) |> elem(0)
      end)

    assert State.actor!(combat.state, "p").orbs == [:lightning]
    assert State.actor!(combat.state, "p").strength == 1
  end

  test "Du-Vu Doll filters drawn Curses and removes only its temporary Strength" do
    combat = item_combat([], relics: ["BGDu-Vu Doll"])
    curse = Card.new("curse", Quantity.literal(:energy, 0), :curse, Program.sequence([]))
    draw = Spire.Event.new(:card_drawn, "p", Quantity.literal(:count, 1), "curse-copy")
    assert Spire.Reactions.record(combat.state, draw).reactions.pending == []
    state = Spire.Reactions.record(combat.state, Spire.Event.with_card_definition(draw, curse))
    [{:reaction, id}] = Combat.legal_actions(%{combat | state: state})
    {combat, _} = Combat.step(%{combat | state: state}, {:reaction, id})
    assert State.actor!(combat.state, "p").strength == 1
    {combat, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert State.actor!(combat.state, "p").strength == 0
  end

  test "White Beast Statue reveals its reward and Meat on the Bone heals in the victory window" do
    combat =
      item_combat(["BGFire Potion"], relics: ["BGWhite Beast Statue", "BGMeat on the Bone"])

    state =
      combat.state
      |> State.put_actor("p", Actor.new(:player, 2, 12))
      |> State.put_actor("e", Actor.new(:enemy, 4, 12))
      |> PotionInventory.put_deck([Potions.fetch!("BGBloodPotion")])

    {combat, _} = Combat.step(%{combat | state: state}, {:use_potion, 0})
    {combat, _} = Combat.step(combat, {:choose_enemy, "e"})
    assert combat.phase == :combat_end
    actions = Combat.legal_actions(combat)
    assert length(actions) == 2

    combat =
      Enum.reduce(actions, combat, fn action, state ->
        Combat.step(state, action) |> elem(0)
      end)

    assert combat.phase == :won
    assert State.actor!(combat.state, "p").hp == 4
    {combat, _} = Combat.step(combat, {:claim_potion_offer, 0})
    assert Enum.map(PotionInventory.get(combat.state, "p").items, & &1.key) == ["BGBloodPotion"]
  end

  test "each die-control relic can affect the common roll only within its own budget" do
    controls = [{"BGTheAbacus", 1}, {"BGToolbox", -1}, {"BGGambling Chip", :reroll}]

    for {key, delta} <- controls do
      combat = item_combat([], relics: [key])
      fresh = Combat.new(combat.state, combat.catalog, "p", ["e"], %{"e" => Program.sequence([])})
      {combat, _} = Combat.start(fresh)
      id = Spire.PowerChange.item_key(:relic, key)
      action = {:die_control, id, nil}
      assert action in Combat.legal_actions(combat)

      case delta do
        :reroll ->
          assert Combat.preview(combat, action).status == :requires_chance
          {combat, _} = Combat.step(combat, action)
          refute action in Combat.legal_actions(combat)

        delta ->
          face = Integer.mod(combat.state.die.face - 1 + delta, 6) + 1
          {combat, _} = Combat.step(combat, action)
          {combat, _} = Combat.step(combat, :lock_die)
          assert combat.state.die.face == face
          assert combat.state.die_control_uses[id] == 1
      end
    end
  end

  defp relic_action(key), do: {:use_relic, Spire.PowerChange.item_key(:relic, key)}

  defp item_combat(keys, options \\ []) do
    {kind, options} = Keyword.pop(options, :kind, :skill)
    {strength, options} = Keyword.pop(options, :strength, 0)
    {relics, options} = Keyword.pop(options, :relics, [])

    cards =
      for key <- ~w(a b c d),
          do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

    daze = Spire.Content.BoardGame.Cards.Dazed.base()

    copies =
      Map.merge(Map.new(cards, &{&1.key, &1.key}), %{"daze-a" => daze.key, "daze-b" => daze.key})

    state =
      %{"p" => Actor.new(:player, 4, 12, strength: strength), "e" => Actor.new(:enemy, 12, 12)}
      |> State.new()
      |> State.put_zones("p", Zones.new(options))
      |> PotionInventory.put("p", PotionInventory.new(Enum.map(keys, &Potions.fetch!/1)))

    state = %{state | die: %Die{initial: 1, face: 1, locked: true}}

    Combat.new(
      state,
      Catalog.new([daze | cards], copies),
      "p",
      ["e"],
      %{"e" => Program.sequence([])},
      relics: Enum.map(relics, &Relics.fetch!/1),
      phase: :play,
      turn: 1
    )
  end

  defp combat(before) do
    cards =
      for key <- ~w(a b c d),
          do: Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

    state =
      %{
        "p" =>
          Actor.new(:player, before["hp"], 10,
            energy: before["energy"],
            strength: before["strength"],
            block: before["block"],
            weak: before["weak"],
            vulnerable: before["vulnerable"]
          ),
        "e" =>
          Actor.new(:enemy, before["enemy_hp"], 12,
            weak: before["enemy_weak"],
            vulnerable: before["enemy_vulnerable"]
          )
      }
      |> State.new()
      |> State.put_zones("p", Zones.new(draw: before["draw"], hand: before["hand"]))
      |> PotionInventory.put(
        "p",
        PotionInventory.new(Enum.map(before["potions"], &Potions.fetch!/1))
      )

    state = %{state | die: %Die{initial: 1, face: 1, locked: true}}

    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, phase: :play, turn: 1)
  end

  defp snapshot(state) do
    player = State.actor!(state, "p")
    enemy = State.actor!(state, "e")
    zones = State.zones!(state, "p")

    %{
      "hp" => player.hp,
      "block" => player.block,
      "energy" => player.energy,
      "strength" => player.strength,
      "weak" => player.weak,
      "vulnerable" => player.vulnerable,
      "enemy_hp" => enemy.hp,
      "enemy_weak" => enemy.weak,
      "enemy_vulnerable" => enemy.vulnerable,
      "hand" => zones.hand,
      "draw" => zones.draw,
      "potions" => Enum.map(PotionInventory.get(state, "p").items, & &1.key)
    }
  end
end
