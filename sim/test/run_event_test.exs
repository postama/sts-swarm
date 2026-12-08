defmodule Spire.RunEventTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, PotionInventory, RNG, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.{Cards, Encounters, Events, Potions, Relics}
  alias Spire.RunMap.Room

  @inventory __DIR__
             |> Path.join("fixtures/catalog_keys.json")
             |> File.read!()
             |> :json.decode()

  defp run(events, options \\ []) do
    strike = Cards.fetch!("BGStrike_R")
    rare = Cards.fetch!("BGFeed")
    curse = Cards.fetch!("BGInjury")

    catalog =
      Catalog.new([strike, strike.upgrade, rare, curse], %{
        "a" => strike.key,
        "b" => rare.key,
        "c" => curse.key
      })

    state = State.new(%{"p" => Actor.new(:player, 12, 12, gold: 8)})

    items =
      RunItems.new(state, "p", catalog, ["a", "b", "c"],
        decks: Keyword.get(options, :decks, %{normal: [strike], curse: [curse], rare: [rare]}),
        bottled: Keyword.get(options, :bottled, [])
      )

    map = RunMap.new([%Room{key: "event", row: 0, kind: :event}], [], "event")
    Run.new(items, %{exordium: map}, Keyword.put(options, :event_decks, %{exordium: events}))
  end

  test "an Event reveals only its current card and returns it to the bottom" do
    a = run(["BGThe Cleric", "BGBeggar", "BGDesigner"])
    b = run(["BGThe Cleric", "BGDesigner", "BGBeggar"])
    a = Run.step(a, {:enter_room, "event"})
    b = Run.step(b, {:enter_room, "event"})
    assert Run.observe(a) == Run.observe(b)
    assert Run.observe(a).event.key == "BGThe Cleric"
    refute inspect(Run.observe(a)) =~ "BGBeggar"

    a = Run.step(a, {:event, "remove"})
    assert State.actor!(a.items.state, "p").gold == 5
    refute {:event, "leave"} in Run.legal_actions(a)

    a = Run.step(a, {:item, {:choose_run_cards, ["a"]}})
    assert a.items.deck == ["b", "c"]
    assert a.event_decks.exordium == ["BGBeggar", "BGDesigner", "BGThe Cleric"]
    assert Run.observe(a).event == nil
  end

  test "Transform menus cannot infer hidden ticket or reward identities from equal deck counts" do
    card = Cards.fetch!("BGAnger")

    first =
      ["BGLiving Wall"]
      |> run(decks: %{normal: [card], rare: []})
      |> Run.step({:enter_room, "event"})

    second =
      ["BGLiving Wall"]
      |> run(decks: %{normal: [:golden_ticket], rare: []})
      |> Run.step({:enter_room, "event"})

    assert Run.observe(first) == Run.observe(second)
    assert {:event, "change"} in Run.legal_actions(first)

    first = Run.step(first, {:event, "change"})
    second = Run.step(second, {:event, "change"})
    assert Run.observe(first) == Run.observe(second)
    resolved = Run.step(second, {:item, {:choose_run_cards, ["a"]}})
    assert resolved.items.deck == second.items.deck
    assert resolved.items.decks.normal == [:golden_ticket]
  end

  test "Falling reveals physical copies and respects bottled eligibility" do
    entered =
      ["BGFalling"]
      |> run(bottled: ["b"])
      |> Run.step({:enter_room, "event"})

    ids = Run.observe(entered).event.revealed_cards
    assert Enum.sort(ids) == ["a", "b", "c"]
    slot = Enum.find_index(ids, &(&1 == "b"))

    refute {:event, Enum.at(["lose_first", "lose_second", "lose_third"], slot)} in Run.legal_actions(
             entered
           )
  end

  test "Bonfire uses the selected physical card's rarity in ordered effects" do
    entered = ["BGBonfire Elementals"] |> run() |> Run.step({:enter_room, "event"})
    injured = put_in(entered.items.state.actors["p"].hp, 4)
    rare = Run.step(injured, {:event, "offer_card", {:card, "b"}})
    curse = Run.step(injured, {:event, "offer_card", {:card, "c"}})

    assert State.actor!(rare.items.state, "p").hp == 12
    assert rare.items.deck == ["a", "c"]
    assert State.actor!(curse.items.state, "p").hp == 3
    assert curse.items.deck == ["a", "b"]
  end

  test "Purifier removes purgeable Curses without touching bottled physical copies" do
    assert Events.fetch!("BGPurificationShrine").key == "BGPurificationShrine"

    entered = ["BGPurificationShrine"] |> run(bottled: ["c"]) |> Run.step({:enter_room, "event"})
    run = Run.step(entered, {:event, "cleanse"})
    assert run.items.deck == ["a", "b", "c"]
  end

  test "a deck service applies Parasite's removal effect to persistent health" do
    entered = ["BGPurificationShrine"] |> run() |> Run.step({:enter_room, "event"})
    items = RunItems.obtain_card(entered.items, Cards.fetch!("BGParasite"))
    resolved = Run.step(%{entered | items: items}, {:event, "cleanse"})
    assert State.actor!(resolved.items.state, "p").hp == 10
    assert resolved.items.deck == ["a", "b"]
  end

  test "first Exordium replacements automatically redraw Dead Adventurer in the same room" do
    run = run(["BGMerchantEncounter", "BGDeadAdventurer", "BGGolden Shrine"])
    start = %Room{key: "camp", kind: :campfire, row: 0}
    event = %Room{key: "event", kind: :event, row: 1}
    map = RunMap.new([start, event], [{"camp", "event"}], "camp")

    run =
      %{run | maps: %{exordium: map}}
      |> Run.step({:enter_room, "camp"})
      |> Run.step(:rest)
      |> Run.step({:enter_room, "event"})

    assert Run.observe(run).position == "event"
    assert Run.observe(run).floor == 2
    assert Run.observe(run).event.key == "BGGolden Shrine"
    assert run.event_decks.exordium == ["BGMerchantEncounter", "BGDeadAdventurer"]
  end

  test "room-changing cards redraw in the first Event even when it comes after floor two" do
    rooms = [
      %Room{key: "first", kind: :campfire, row: 0},
      %Room{key: "second", kind: :campfire, row: 1},
      %Room{key: "event", kind: :event, row: 2}
    ]

    map = RunMap.new(rooms, [{"first", "second"}, {"second", "event"}], "first")

    run =
      run(["BGHallwayEncounter", "BGMerchantEncounter", "BGDeadAdventurer", "BGGolden Shrine"])

    arrived =
      put_in(run.maps[:exordium], map)
      |> Run.step({:enter_room, "first"})
      |> Run.step(:rest)
      |> Run.step({:enter_room, "second"})
      |> Run.step(:rest)
      |> Run.step({:enter_room, "event"})

    assert Run.observe(arrived).floor == 3
    assert Run.observe(arrived).event.key == "BGGolden Shrine"

    assert arrived.event_decks.exordium == [
             "BGHallwayEncounter",
             "BGMerchantEncounter",
             "BGDeadAdventurer"
           ]
  end

  test "Woman in Blue sells one or two potions at the printed Gold thresholds" do
    potions = Enum.map(["BGBloodPotion", "BGGamblersBrew"], &Potions.fetch!/1)

    run = run(["BGThe Woman in Blue"])

    entered =
      update_in(run.items.state, &PotionInventory.put_deck(&1, potions))
      |> Run.step({:enter_room, "event"})

    for {gold, options} <- [
          {0, ["leave"]},
          {1, ["buy_one", "leave"]},
          {2, ["buy_one", "buy_two", "leave"]}
        ] do
      event = put_in(entered.items.state.actors["p"].gold, gold)
      assert Run.legal_actions(event) == Enum.map(options, &{:event, &1})
      assert Enum.map(Run.observe(event).event.options, & &1.key) == options
    end

    for {price, option} <- [{1, "buy_one"}, {2, "buy_two"}] do
      purchased =
        put_in(entered.items.state.actors["p"].gold, price)
        |> Run.step({:event, option})

      assert %{gold: 0, hp: 12} = Run.observe(purchased).items.state.actors["p"]
      assert PotionInventory.offers(purchased.items.state, "p") == Enum.take(potions, price)

      claimed =
        Enum.reduce(1..price, purchased, fn _, run ->
          Run.step(run, {:item, {:claim_potion_offer, 0}})
        end)

      assert PotionInventory.get(claimed.items.state, "p").items == Enum.take(potions, price)
      assert Run.observe(claimed).event == nil
    end
  end

  test "Cursed Tome defers the Curse until the rare reward is chosen" do
    curse = Cards.fetch!("BGParasite")
    rares = Enum.map(["BGFeed", "BGBarricade", "BGOffering"], &Cards.fetch!/1)

    entered =
      ["BGCursed Tome"]
      |> run(decks: %{rare: rares, curse: [curse]})
      |> Run.step({:enter_room, "event"})

    offered = Run.step(entered, {:event, "curse_and_rare_offer"})
    observed = Run.observe(offered).items
    assert %{kind: :rare, cards: cards} = observed.pending
    assert length(cards) == 3
    assert observed.deck == Run.observe(entered).items.deck
    assert observed.deck_counts.curse == 1

    resolved = Run.step(offered, {:item, {:claim_run_reward, 0}})
    [rare_copy, curse_copy] = resolved.items.deck -- entered.items.deck
    assert Catalog.card!(resolved.items.catalog, resolved.items.state, rare_copy) == hd(rares)
    assert Catalog.card!(resolved.items.catalog, resolved.items.state, curse_copy) == curse
    assert Run.observe(resolved).event == nil
  end

  test "Cursed Tome grants the random rare before lethal HP loss" do
    rare = Cards.fetch!("BGBarricade")
    entered = ["BGCursed Tome"] |> run(decks: %{rare: [rare]}) |> Run.step({:enter_room, "event"})
    injured = put_in(entered.items.state.actors["p"].hp, 2)
    defeated = Run.step(injured, {:event, "rare_card"})

    [copy] = defeated.items.deck -- injured.items.deck
    assert Catalog.card!(defeated.items.catalog, defeated.items.state, copy) == rare
    assert Run.observe(defeated).phase == :lost
  end

  test "Cursed Tome waits for the normal reward choice before lethal HP loss" do
    card = Cards.fetch!("BGAnger")

    entered =
      ["BGCursed Tome"] |> run(decks: %{normal: [card]}) |> Run.step({:enter_room, "event"})

    injured = put_in(entered.items.state.actors["p"].hp, 1)
    offered = Run.step(injured, {:event, "normal_pack"})

    assert Run.observe(offered).items.state.actors["p"].hp == 1
    assert %{kind: :normal, cards: [_]} = Run.observe(offered).items.pending

    defeated = Run.step(offered, {:item, {:claim_run_reward, 0}})
    [copy] = defeated.items.deck -- injured.items.deck
    assert Catalog.card!(defeated.items.catalog, defeated.items.state, copy) == card
    assert Run.observe(defeated).phase == :lost
  end

  test "Augmenter completes the upgrade or both transforms before lethal HP loss" do
    replacements = Enum.map(["BGAnger", "BGCleave"], &Cards.fetch!/1)

    entered =
      ["BGDrug Dealer"]
      |> run(decks: %{normal: replacements})
      |> Run.step({:enter_room, "event"})

    for {option, hp, copies} <- [{"drink_vial", 1, ["a"]}, {"test_subject", 2, ["a", "b"]}] do
      injured = put_in(entered.items.state.actors["p"].hp, hp)
      choosing = Run.step(injured, {:event, option})

      assert Run.observe(choosing).items.state.actors["p"].hp == hp
      assert choosing.items.deck == injured.items.deck
      action = {:item, {:choose_run_cards, copies}}
      assert action in Run.legal_actions(choosing)

      defeated = Run.step(choosing, action)
      assert Run.observe(defeated).phase == :lost

      if option == "drink_vial" do
        assert Catalog.card!(defeated.items.catalog, defeated.items.state, "a") ==
                 Cards.fetch!("BGStrike_R").upgrade
      else
        assert injured.items.deck -- defeated.items.deck == copies

        assert Enum.map(defeated.items.deck -- injured.items.deck, fn copy ->
                 Catalog.card!(defeated.items.catalog, defeated.items.state, copy)
               end) == replacements
      end
    end
  end

  test "Mind Bloom upgrades before an otherwise lethal HP loss" do
    entered = ["BGMindBloom"] |> run() |> Run.step({:enter_room, "event"})
    entered = put_in(entered.items.state.actors["p"].hp, 3)
    choosing = Run.step(entered, {:event, "awake"})

    assert choosing.phase == :event
    assert State.actor!(choosing.items.state, "p").hp == 3
    action = {:item, {:choose_run_cards, ["a", "b"]}}
    assert action in Run.legal_actions(choosing)

    lost = Run.step(choosing, action)
    assert lost.phase == :lost
    assert State.actor!(lost.items.state, "p").hp == 0

    assert Catalog.card!(lost.items.catalog, lost.items.state, "a") ==
             Cards.fetch!("BGStrike_R").upgrade

    assert Catalog.card!(lost.items.catalog, lost.items.state, "b") ==
             Cards.fetch!("BGFeed").upgrade
  end

  test "Dead Adventurer's Elite fight carries a spent once-per-room die relic" do
    initial =
      ["BGGolden Shrine", "BGDeadAdventurer"]
      |> run(encounter_decks: %{exordium: %{elite: ["BoardGame:Gremlin Nob"]}})
      |> pass_first_event()

    toolbox = Relics.fetch!("BGToolbox")
    abacus = Relics.fetch!("BGTheAbacus")
    initial = update_in(initial.items, &(&1 |> RunItems.equip(toolbox) |> RunItems.equip(abacus)))
    event = Run.step(initial, {:enter_room, "event"})
    assert event.event.definition.key == "BGDeadAdventurer"

    {rolled, relic} =
      Enum.find_value(0..30, fn seed ->
        candidate =
          Run.step(put_in(event.items.state.rng, Spire.RNG.new(seed)), {:event, "search"})

        case candidate.items.state.die.face do
          1 -> {candidate, abacus}
          2 -> {candidate, toolbox}
          3 -> {candidate, toolbox}
          _ -> nil
        end
      end)

    id = Spire.PowerChange.item_key(:relic, relic.key)

    other =
      Spire.PowerChange.item_key(:relic, if(relic == toolbox, do: abacus.key, else: toolbox.key))

    modified = Run.step(rolled, {:item, {:die_control, id, nil}})
    locked = Run.step(modified, {:item, :lock_event_die})

    combat = locked |> Run.step({:event, "fight"}) |> Run.step(:begin_combat)
    assert combat.combat.state.die_control_uses == %{id => 1}
    refute {:combat, {:die_control, id, nil}} in Run.legal_actions(combat)
    assert {:combat, {:die_control, other, nil}} in Run.legal_actions(combat)
  end

  test "Dead Adventurer grants the drawn Elite's rewards after a roll or Gambler's Brew" do
    elite = "BoardGame:Gremlin Nob"
    brew = Potions.fetch!("BGGamblersBrew")

    event =
      ["BGGolden Shrine", "BGDeadAdventurer"]
      |> run(encounter_decks: %{exordium: %{elite: [elite]}})
      |> pass_first_event()
      |> Run.step({:enter_room, "event"})

    event =
      update_in(event.items.state, fn state ->
        PotionInventory.put(state, "p", PotionInventory.new([brew]))
      end)

    for {seed, actions} <- [
          {3, [{:event, "fight"}]},
          {11, [{:event, "fight"}]},
          {0, [{:event, "use_gamblers_brew", {:potion, 0}}, {:event, "brew_fight"}]}
        ] do
      locked =
        put_in(event.items.state.rng, RNG.new(seed))
        |> Run.step({:event, "search"})
        |> Run.step({:item, :lock_event_die})

      combat = actions |> Enum.reduce(locked, &Run.step(&2, &1)) |> Run.step(:begin_combat)
      assert combat.combat.encounter_reward == Encounters.fetch!(elite).reward

      won = put_in(combat.combat.phase, :won)
      rewards = Run.step(won, :finish_combat)
      assert rewards.rewards.hidden == %{gold: 2, relic: 1}
    end
  end

  test "Ancient Temple offers its relic before losing HP through Block" do
    relic = Relics.fetch!("BGRegal Pillow")

    entered =
      ["BGGolden Idol"] |> run(decks: %{relic: [relic]}) |> Run.step({:enter_room, "event"})

    entered = put_in(entered.items.state.actors["p"].block, 1)
    chosen = Run.step(entered, {:event, "take"})
    assert State.actor!(chosen.items.state, "p").hp == 12
    assert chosen.items.pending.cards == [relic]

    resolved = Run.step(chosen, {:item, {:claim_run_reward, 0}})
    assert RunItems.owned_relics(resolved.items) == [relic]
    assert %{hp: 11, block: 1} = State.actor!(resolved.items.state, "p")

    skipped = Run.step(chosen, {:item, :skip_run_reward})
    assert RunItems.owned_relics(skipped.items) == []
    assert skipped.items.decks.relic == [relic]
    assert %{hp: 11, block: 1} = State.actor!(skipped.items.state, "p")
  end

  test "Transmogrifier's Sacrifice gains the Curse after both chosen transforms" do
    replacements = Enum.map(["BGAnger", "BGCleave"], &Cards.fetch!/1)
    curse = Cards.fetch!("BGParasite")

    choosing =
      ["BGTransmorgrifier"]
      |> run(decks: %{normal: replacements, curse: [curse]})
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "transform_two_and_curse"})
      |> Run.step({:event, "choose_two"})

    assert choosing.items.deck == ["a", "b", "c"]
    assert choosing.items.decks.curse == [curse]

    resolved = Run.step(choosing, {:item, {:choose_run_cards, ["a", "b"]}})
    assert resolved.items.decks.curse == []
    assert resolved.items.decks.normal == []
    assert ["c" | gained] = resolved.items.deck

    assert Enum.map(gained, &Catalog.card!(resolved.items.catalog, resolved.items.state, &1)) ==
             replacements ++ [curse]

    assert Run.observe(resolved).event == nil
  end

  test "Ominous Forge upgrades the chosen card before lethal HP loss" do
    entered = ["BGAccursed Blacksmith"] |> run() |> Run.step({:enter_room, "event"})
    entered = put_in(entered.items.state.actors["p"].hp, 2)
    choosing = Run.step(entered, {:event, "forge"})
    assert State.actor!(choosing.items.state, "p").hp == 2

    resolved = Run.step(choosing, {:item, {:choose_run_cards, ["a"]}})
    assert Catalog.card!(resolved.items.catalog, resolved.items.state, "a").key == "BGStrike_R+"
    assert resolved.phase == :lost
  end

  test "Upgrade Shrine's Sacrifice upgrades two random cards before lethal HP loss" do
    entered = ["BGUpgrade Shrine"] |> run() |> Run.step({:enter_room, "event"})
    entered = put_in(entered.items.state.actors["p"].hp, 2)
    resolved = Run.step(entered, {:event, "sacrifice"})

    assert Catalog.card!(resolved.items.catalog, resolved.items.state, "a").key == "BGStrike_R+"
    assert Catalog.card!(resolved.items.catalog, resolved.items.state, "b").key == "BGFeed+"
    assert resolved.phase == :lost
  end

  test "World of Goop still grants the Curse if its relic is declined" do
    relic = Relics.fetch!("BGRegal Pillow")
    curse = Cards.fetch!("BGParasite")

    run =
      ["BGWorldOfGoop"]
      |> run(decks: %{relic: [relic], curse: [curse]})
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "gain_relic"})
      |> Run.step({:item, :skip_run_reward})

    assert run.items.decks.relic == [relic]
    assert run.items.decks.curse == []
    copy = List.last(run.items.deck)
    assert Catalog.card!(run.items.catalog, run.items.state, copy) == curse
    assert Run.observe(run).event == nil
  end

  test "Wing Statue removal and World of Goop gold precede their HP loss" do
    wing = ["BGGolden Wing"] |> run() |> Run.step({:enter_room, "event"})
    wing = put_in(wing.items.state.actors["p"].hp, 2)
    removal = Run.step(wing, {:event, "purge"})
    assert State.actor!(removal.items.state, "p").hp == 2

    defeated = Run.step(removal, {:item, {:choose_run_cards, ["a"]}})
    assert defeated.items.deck == ["b", "c"]
    assert Run.observe(defeated).phase == :lost

    goop = ["BGWorldOfGoop"] |> run() |> Run.step({:enter_room, "event"})
    goop = put_in(goop.items.state.actors["p"], Actor.new(:player, 2, 12, gold: 8, block: 5))
    defeated = Run.step(goop, {:event, "gather_gold"})
    assert %{hp: 0, gold: 11, block: 5} = State.actor!(defeated.items.state, "p")
    assert Run.observe(defeated).phase == :lost
  end

  test "Big Fish keeps the Curse hidden until the optional relic resolves" do
    curse = Cards.fetch!("BGInjury")
    relic = Relics.fetch!("BGRegal Pillow")

    entered =
      ["BGBig Fish"]
      |> run(decks: %{curse: [curse], relic: [relic]})
      |> Run.step({:enter_room, "event"})

    chosen = Run.step(entered, {:event, "box"})
    other = put_in(entered.items.decks[:curse], [Cards.fetch!("BGParasite")])
    assert Run.observe(chosen) == Run.observe(Run.step(other, {:event, "box"}))
    assert chosen.items.decks.curse == [curse]
    assert chosen.items.deck == entered.items.deck

    for {action, owned, remaining} <- [
          {{:claim_run_reward, 0}, [relic], []},
          {:skip_run_reward, [], [relic]}
        ] do
      resolved = Run.step(chosen, {:item, action})
      assert RunItems.owned_relics(resolved.items) == owned
      assert resolved.items.decks.relic == remaining
      assert resolved.items.decks.curse == []

      assert Catalog.card!(
               resolved.items.catalog,
               resolved.items.state,
               List.last(resolved.items.deck)
             ) ==
               curse
    end

    omamori = Relics.fetch!("BGOmamori")

    protected =
      entered
      |> put_in([Access.key(:items), Access.key(:decks), :relic], [omamori])
      |> Run.step({:event, "box"})
      |> Run.step({:item, {:claim_run_reward, 0}})

    assert RunItems.owned_relics(protected.items) == [omamori]
    assert protected.items.decks.curse == [curse]
    assert protected.items.deck == entered.items.deck
  end

  test "Big Fish prioritizes an unupgraded Strike for its tagged removal" do
    entered = ["BGBig Fish"] |> run() |> Run.step({:enter_room, "event"})

    items =
      entered.items |> RunItems.smith("a") |> RunItems.obtain_card(Cards.fetch!("BGStrike_R"))

    basic = List.last(items.deck)
    resolved = Run.step(%{entered | items: items}, {:event, "remove_strike"})
    assert "a" in resolved.items.deck
    refute basic in resolved.items.deck
  end

  test "Face Trader offers the newly acquired relic as a possible payment" do
    relic = Relics.fetch!("BGRegal Pillow")

    run =
      ["BGFaceTrader"]
      |> run(decks: %{relic: [relic]})
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "trade"})
      |> Run.step({:item, {:claim_run_reward, 0}})

    assert {:event, "give", {:relic, relic.key}} in Run.legal_actions(run)
    resolved = Run.step(run, {:event, "give", {:relic, relic.key}})
    assert RunItems.owned_relics(resolved.items) == []
    assert resolved.items.decks.relic == [relic]
    assert Run.observe(resolved).event == nil
  end

  test "Note for Yourself uses the other character's physical ticket and rare" do
    rare = Cards.fetch!("BGAdrenaline")
    decks = %{normal_silent: [:golden_ticket], rare_silent: [rare]}

    run =
      ["BGANoteForYourself"]
      |> run(character: :ironclad, decks: decks)
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "continue"})

    refute {:event, "ironclad"} in Run.legal_actions(run)
    run = run |> Run.step({:event, "silent"}) |> Run.step({:item, {:claim_run_reward, 0}})
    assert run.items.decks.normal_silent == [:golden_ticket]
    assert run.items.decks.rare_silent == []
    assert Catalog.card!(run.items.catalog, run.items.state, List.last(run.items.deck)) == rare
  end

  test "Note for Yourself grants a Shard only for an acquired card that uses the foreign board" do
    for {character, key, shard?} <- [
          {:defect, "BGGoForTheEyes", false},
          {:defect, "BGCoolheaded", true},
          {:watcher, "BGFearNoEvil", true}
        ] do
      {deck, _rare} = RunItems.foreign_decks(character)
      card = Cards.fetch!(key)

      offer =
        ["BGANoteForYourself"]
        |> run(character: :ironclad, decks: %{deck => [card]})
        |> Run.step({:enter_room, "event"})
        |> Run.step({:event, "continue"})
        |> Run.step({:event, Atom.to_string(character)})

      refute Map.has_key?(offer.items.relics, "BGPrismaticShard")
      skipped = Run.step(offer, {:item, :skip_run_reward})
      refute Map.has_key?(skipped.items.relics, "BGPrismaticShard")

      claimed =
        Run.step(Codec.decode_run(Codec.encode_run(offer)), {:item, {:claim_run_reward, 0}})

      assert Map.has_key?(claimed.items.relics, "BGPrismaticShard") == shard?
      assert claimed.items.decks[deck] == []
    end
  end

  test "the Library reveals five physical cards and returns them when Read is declined" do
    cards = Enum.map(["BGAnger", "BGCleave", "BGHeadbutt", "BGTrue Grit"], &Cards.fetch!/1)
    rare = Cards.fetch!("BGFeed")

    read =
      ["BGThe Library"]
      |> run(decks: %{normal: [:golden_ticket | cards], rare: [rare]})
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "read"})

    assert read.items.pending.cards == [rare | cards]
    assert read.items.decks.normal == [:golden_ticket]
    assert read.items.decks.rare == []

    declined = Run.step(read, {:item, :skip_run_reward})
    assert declined.items.deck == read.items.deck
    assert declined.items.decks.normal == [:golden_ticket | cards]
    assert declined.items.decks.rare == [rare]
  end

  test "the Library's Sleep uses ordinary healing even with Campfire policies and hooks" do
    entered =
      ["BGThe Library"]
      |> run(daily: [:night_terrors])
      |> Run.step({:enter_room, "event"})

    items =
      Enum.reduce(["BGRegal Pillow", "BGPeace Pipe", "BGCoffee Dripper"], entered.items, fn key,
                                                                                            items ->
        RunItems.equip(items, Relics.fetch!(key))
      end)

    entered = %{entered | items: items}
    injured = put_in(entered.items.state.actors["p"].hp, 4)
    action = {:event, "sleep"}
    rested = Run.step(injured, action)
    assert Run.observe(rested).items.state.actors["p"].hp == 7
    assert rested.items.deck == injured.items.deck
    assert Run.observe(rested).event == nil
    assert Run.preview(injured, action).observation == Run.observe(rested)

    assert Spire.Consequence.preview(injured, action) ==
             Spire.ObservedConsequence.preview(injured, action)
  end

  test "a Colosseum fight consumes its physical deck and keeps the selected encounter reward" do
    decks = %{exordium: %{elite: ["BoardGame:Gremlin Nob"], combat: ["BGCultist"]}}

    run =
      ["BGColosseum"]
      |> run(encounter_decks: decks)
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "continue"})

    assert Enum.map(Run.observe(run).event.options, &{&1.key, &1.encounter_kind}) == [
             {"warm_up", :combat},
             {"main_event", :elite}
           ]

    other = put_in(run.encounter_decks[:exordium][:elite], ["BoardGame:Lagavulin"])
    assert Run.observe(run) == Run.observe(other)
    run = Run.step(run, {:event, "main_event"})
    refute inspect(Run.observe(run)) =~ "BGGremlinNob"
    assert Run.legal_actions(run) == [:begin_combat]
    run = Run.step(run, :begin_combat)
    assert run.encounter_decks.exordium.elite == []
    assert run.encounter_decks.exordium.combat == ["BGCultist"]
    assert run.combat.encounter_reward.key == "BoardGame:Gremlin Nob"
    assert run.combat.encounter_reward.gold == 2
    assert run.combat.encounter_reward.relic
  end

  test "an Event encounter excludes unavailable physical decks from legal options" do
    run =
      ["BGColosseum"]
      |> run(encounter_decks: %{exordium: %{elite: [], combat: ["BGCultist"]}})
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "continue"})

    assert Run.legal_actions(run) == [{:event, "warm_up"}]
    assert Enum.map(Run.observe(run).event.options, & &1.key) == ["warm_up"]
  end

  test "Mind Bloom upgrades both chosen cards before applying its HP loss" do
    entered = ["BGMindBloom"] |> run() |> Run.step({:enter_room, "event"})
    injured = put_in(entered.items.state.actors["p"].hp, 3)
    chosen = Run.step(injured, {:event, "awake"})
    assert State.actor!(chosen.items.state, "p").hp == 3

    defeated = Run.step(chosen, {:item, {:choose_run_cards, ["a", "b"]}})
    assert Catalog.card!(defeated.items.catalog, defeated.items.state, "a").key == "BGStrike_R+"
    assert Catalog.card!(defeated.items.catalog, defeated.items.state, "b").key == "BGFeed+"
    assert Run.observe(defeated).phase == :lost
  end

  test "Knowing Skull resolves the reward before the HP loss" do
    entered =
      ["BGKnowing Skull"]
      |> run()
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "ask"})

    dying = put_in(entered.items.state.actors["p"].hp, 1)
    defeated = Run.step(dying, {:event, "first_gold"})
    assert State.actor!(defeated.items.state, "p").gold == 11
    assert Run.observe(defeated).phase == :lost

    offered = Run.step(entered, {:event, "first_card"})
    assert State.actor!(offered.items.state, "p").hp == 12
    assert offered.items.pending.kind == :normal
    resolved = Run.step(offered, {:item, :skip_run_reward})
    assert State.actor!(resolved.items.state, "p").hp == 11
    assert {:event, "after_card_leave"} in Run.legal_actions(resolved)
  end

  test "Merchant Encounter opens the same physical Merchant visit" do
    card = Cards.fetch!("BGAnger")

    run =
      ["BGGolden Shrine", "BGMerchantEncounter"]
      |> run(decks: %{normal: [card]})
      |> pass_first_event()
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "browse"})

    assert {:shop, {:buy_shop_item, 0}} in Run.legal_actions(run)
    purchased = Run.step(run, {:shop, {:buy_shop_item, 0}})
    assert State.actor!(purchased.items.state, "p").gold == 8
    assert purchased.items.decks.normal == []
  end

  test "die outcomes stay unavailable until the shared die is locked" do
    run =
      ["BGWheel of Change"]
      |> run()
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "spin"})

    assert Run.legal_actions(run) == [{:item, :lock_event_die}]
    face = Run.observe(run).items.state.die.face
    locked = Run.step(run, {:item, :lock_event_die})
    assert {:event, "take_#{face}"} in Run.legal_actions(locked)
    assert [option] = Run.observe(locked).event.options

    assert option.requirements.die_faces == [
             Spire.Quantity.mechanics(Spire.Quantity.literal(:die_face, face))
           ]

    for other <- 1..6, other != face do
      refute {:event, "take_#{other}"} in Run.legal_actions(locked)
    end
  end

  test "the Wheel Curse prize uses the last physical copy when only one remains" do
    curse = Cards.fetch!("BGParasite")
    run = run(["BGWheel of Change"], decks: %{curse: [curse]})

    run =
      put_in(run.items.state.rng, RNG.new(11))
      |> Run.step({:enter_room, "event"})
      |> Run.step({:event, "spin"})
      |> Run.step({:item, :lock_event_die})
      |> Run.step({:event, "take_2"})

    assert run.items.decks.curse == []
    assert Catalog.card!(run.items.catalog, run.items.state, List.last(run.items.deck)) == curse
    assert Run.observe(run).event == nil
  end

  test "Wheel of Change resolves each printed face by roll and by Gambler's Brew" do
    curse = Cards.fetch!("BGParasite")
    spare_curse = Cards.fetch!("BGInjury")
    relic = Relics.fetch!("BGRegal Pillow")
    brew = Potions.fetch!("BGGamblersBrew")

    event =
      ["BGWheel of Change"]
      |> run(decks: %{curse: [curse, spare_curse], relic: [relic]})
      |> Run.step({:enter_room, "event"})

    event = put_in(event.items.state.actors["p"].hp, 7)
    event = put_in(event.items.state.actors["p"].block, 2)

    event =
      update_in(event.items.state, &PotionInventory.put(&1, "p", PotionInventory.new([brew])))

    for {face, seed} <- [{1, 3}, {2, 11}, {3, 4}, {4, 1}, {5, 6}, {6, 0}],
        method <- [:take, :brew] do
      roll_seed = if method == :take, do: seed, else: 0

      locked =
        put_in(event.items.state.rng, RNG.new(roll_seed))
        |> Run.step({:event, "spin"})
        |> Run.step({:item, :lock_event_die})

      assert locked.items.state.die.face == if(method == :take, do: face, else: 6)

      choosing =
        case method do
          :take -> locked
          :brew -> Run.step(locked, {:event, "use_gamblers_brew", {:potion, 0}})
        end

      resolved = Run.step(choosing, {:event, "#{method}_#{face}"})

      case face do
        1 ->
          assert State.actor!(resolved.items.state, "p").hp == 12

        2 ->
          copy = List.last(resolved.items.deck)
          assert Catalog.card!(resolved.items.catalog, resolved.items.state, copy) == curse
          assert resolved.items.decks.curse == [spare_curse]

        3 ->
          removed = Run.step(resolved, {:item, {:choose_run_cards, ["a"]}})
          assert removed.items.deck == ["b", "c"]

        4 ->
          claimed = Run.step(resolved, {:item, {:claim_run_reward, 0}})
          assert RunItems.owned_relics(claimed.items) == [relic]

        5 ->
          assert State.actor!(resolved.items.state, "p").gold == 12

        6 ->
          assert %{hp: 5, block: 2} = State.actor!(resolved.items.state, "p")
      end
    end
  end

  test "Wheel of Change uses the adjusted face after Abacus +1 or Toolbox -1" do
    relic = Relics.fetch!("BGRegal Pillow")

    for {key, seed, before, after_adjustment, pending} <- [
          {"BGTheAbacus", 4, 3, 4, %{cards: [relic]}},
          {"BGToolbox", 1, 4, 3, %{op: :remove_cards}}
        ] do
      event = run(["BGWheel of Change"], decks: %{relic: [relic]})
      event = update_in(event.items, &RunItems.equip(&1, Relics.fetch!(key)))

      rolled =
        put_in(event.items.state.rng, RNG.new(seed))
        |> Run.step({:enter_room, "event"})
        |> Run.step({:event, "spin"})

      assert rolled.items.state.die.face == before
      id = Spire.PowerChange.item_key(:relic, key)

      locked =
        rolled
        |> Run.step({:item, {:die_control, id, nil}})
        |> Run.step({:item, :lock_event_die})

      action = {:event, "take_#{after_adjustment}"}
      assert locked.items.state.die.face == after_adjustment
      assert Run.legal_actions(locked) == [action]
      assert Map.take(Run.step(locked, action).items.pending, Map.keys(pending)) == pending
    end
  end

  test "all 41 inventoried Events can resolve their initial options through to a room transition" do
    assert map_size(Events.all()) == 41
    assert Enum.sort(Map.keys(Events.all())) == @inventory["catalog"]["events"]

    for {region, base, harder} <- [{:exordium, 12, 18}, {:city, 14, 19}, {:beyond, 11, 13}] do
      assert length(Events.pool(region, 0, false)) == base
      assert length(Events.pool(region, 3, false)) == harder
      for key <- Events.pool(region, 3, true), do: assert(Events.fetch!(key).key == key)
    end

    assert "BGSensoryStone" in Events.pool(:beyond, 0, true)

    relics = Enum.map(["BGAnchor", "BGRegal Pillow", "BGLantern"], &Relics.fetch!/1)
    card = Cards.fetch!("BGAnger")
    rare = Cards.fetch!("BGFeed")
    curse = Cards.fetch!("BGInjury")
    decks = %{normal: List.duplicate(card, 6), rare: [rare], curse: [curse, curse], relic: relics}

    for {key, definition} <- Enum.sort(Events.all()) do
      run =
        if definition.first_floor_skip and is_nil(definition.first_skip_option) do
          run(["BGGolden Shrine", key], decks: decks, character: :ironclad) |> pass_first_event()
        else
          run([key], decks: decks, character: :ironclad)
        end

      run = Run.step(run, {:enter_room, "event"})
      assert Run.observe(run).event.key == key
      actions = Enum.filter(Run.legal_actions(run), &(is_tuple(&1) and elem(&1, 0) == :event))
      assert actions != []

      for action <- actions do
        next = Run.step(run, action)
        assert next == Run.step(run, action)
        assert finish_event(next, 30).phase in [:travel, :event_combat, :room, :lost]
      end
    end
  end

  defp pass_first_event(run) do
    first = %Room{key: "first", kind: :event, row: 0}
    event = %Room{key: "event", kind: :event, row: 1}
    map = RunMap.new([first, event], [{"first", "event"}], "first")

    put_in(run.maps[:exordium], map)
    |> Run.step({:enter_room, "first"})
    |> Run.step({:event, "pray"})
  end

  test "N'loth's selected relic stays hidden until the payment" do
    keys = ["BGAnchor", "BGRegal Pillow"]
    run = run(["BGNloth"])
    items = Enum.reduce(keys, run.items, &RunItems.equip(&2, Relics.fetch!(&1)))

    [first, second] =
      1..12
      |> Enum.map(fn seed ->
        Run.step(%{run | items: items, rng: Spire.RNG.new(seed)}, {:enter_room, "event"})
      end)
      |> Enum.uniq_by(& &1.event.hidden_relic)

    refute first.event.hidden_relic == second.event.hidden_relic
    assert Run.observe(first) == Run.observe(second)

    first = Run.step(first, {:event, "give_relic"})
    second = Run.step(second, {:event, "give_relic"})
    refute Run.observe(first).items.relics == Run.observe(second).items.relics
  end

  defp finish_event(%{phase: :event} = run, budget) when budget > 0 do
    [action | _] = Run.legal_actions(run)
    finish_event(Run.step(run, action), budget - 1)
  end

  defp finish_event(run, _budget), do: run
end
