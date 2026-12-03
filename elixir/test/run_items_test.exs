defmodule Spire.RunItemsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, CardFilter, Catalog, Codec, Effect, Power, Program, Quantity, Relic}
  alias Spire.{RunItemEffect, RunItemHook, RunItems, State, Target}

  defp run(options \\ []) do
    state = State.new(%{"p" => Actor.new(:player, 3, 12)})
    upgraded = Card.new("skill+", q(:energy, 0), :skill, Program.sequence([]))
    base = Card.new("skill", q(:energy, 1), :skill, Program.sequence([]), upgrade: upgraded)
    curse = Card.new("curse", q(:energy, 0), :curse, Program.sequence([]))
    catalog = Catalog.new([base, upgraded], %{"a" => "skill", "b" => "skill"})
    options = Keyword.put_new(options, :decks, %{normal: [base], rare: [base], curse: [curse]})
    RunItems.new(state, "p", catalog, ["a", "b"], options)
  end

  test "equip hooks exhaust their choices before queued later rewards" do
    upgrade = RunItemEffect.new(:upgrade_cards, q(:count, 1), minimum: 1)
    gold = Effect.gain_gold(Target.relative(:self), q(:gold, 4))

    relic =
      Relic.new("sample", Power.new("sample", []),
        consume_on: :equip,
        run_hooks: [RunItemHook.new(:equip, [upgrade, gold])]
      )

    run = RunItems.equip(run(), relic)
    assert RunItems.owned_relics(run) == []
    assert State.actor!(run.state, "p").gold == 0
    assert RunItems.legal_actions(run) == [{:choose_run_cards, ["a"]}, {:choose_run_cards, ["b"]}]
    run = RunItems.step(run, {:choose_run_cards, ["b"]})
    assert Catalog.card!(run.catalog, "b").key == "skill+"
    assert State.actor!(run.state, "p").gold == 4
  end

  test "consumable acquisition modifiers spend only on eligible physical gains" do
    rule = RunItemEffect.new(:upgrade_obtained, q(:count, 1), filter: CardFilter.kind(:skill))

    relic =
      Relic.new("sample", Power.new("sample", []),
        charges: q(:count, 1),
        consume_on: :depletion,
        run_hooks: [RunItemHook.new(:passive, [rule])]
      )

    run =
      run(decks: %{relic: [relic]})
      |> RunItems.resolve_effects([RunItemEffect.new(:relic_offer, q(:count, 1))])
      |> RunItems.step({:claim_run_reward, 0})

    card = Catalog.card!(run.catalog, "a")
    run = RunItems.obtain_card(run, card)
    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).key == "skill+"
    assert RunItems.owned_relics(run) == []
    assert run.decks.relic == [relic]
    run = RunItems.obtain_card(run, card)
    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).key == "skill"
  end

  test "reward choices reveal only one pack and rotate skipped physical cards" do
    rule = RunItemEffect.new(:normal_packs, q(:count, 2))

    relic =
      Relic.new("sample", Power.new("sample", []),
        consume_on: :equip,
        run_hooks: [RunItemHook.new(:equip, [rule])]
      )

    run = RunItems.equip(run(), relic)
    assert RunItems.legal_actions(run) == [{:claim_run_reward, 0}, :skip_run_reward]
    preview = RunItems.observe(run)
    assert preview.deck_counts.normal == 0
    run = RunItems.step(run, :skip_run_reward)
    assert RunItems.legal_actions(run) == [{:claim_run_reward, 0}, :skip_run_reward]
    run = RunItems.step(run, {:claim_run_reward, 0})
    assert length(run.deck) == 3
    assert RunItems.legal_actions(run) == []
  end

  test "boss relic restrictions and equip effects use shared run and combat state" do
    catalog = Spire.Content.BoardGame.Relics

    for {key, policy} <- [{"BGCoffee Dripper", :block_rest}, {"BGFusion Hammer", :block_smith}] do
      run = RunItems.equip(run(), catalog.fetch!(key))
      assert RunItems.policy?(run, policy)
    end

    marked = RunItems.equip(run(), catalog.fetch!("BGMarkOfPain"))
    assert State.actor!(marked.state, "p").max_hp == 6

    cursed = RunItems.equip(run(), catalog.fetch!("BGCursed Key"))

    assert Enum.map(cursed.deck, &Catalog.card!(cursed.catalog, cursed.state, &1).kind) ==
             [:skill, :skill, :curse]

    for {key, resource} <- [{"BGEctoplasm", :gold}, {"BGSozu", :potions}] do
      run = RunItems.equip(run(), catalog.fetch!(key))
      assert Power.blocks_gain?(run.state, "p", resource)
    end

    for key <- ["BGDiscardedHallwayEvent", "BGDiscardedMerchantEvent", "BGDiscardedOld Coin"] do
      run = run()
      assert RunItems.equip(run, catalog.fetch!(key)) == run
    end
  end

  test "campfire, Event and equip relics route through the corresponding run events" do
    catalog = Spire.Content.BoardGame.Relics

    run =
      run()
      |> RunItems.equip(catalog.fetch!("BGRegal Pillow"))
      |> RunItems.equip(catalog.fetch!("BGPeace Pipe"))
      |> RunItems.equip(catalog.fetch!("BGSsserpentHead"))
      |> RunItems.rest(q(:hp, 3))

    assert State.actor!(run.state, "p").hp == 9
    assert {:choose_run_cards, []} in RunItems.legal_actions(run)
    run = RunItems.step(run, {:choose_run_cards, ["a"]})
    run = RunItems.dispatch(run, :event_entered)
    run = RunItems.equip(run, catalog.fetch!("BGOld Coin"))
    assert State.actor!(run.state, "p").gold == 12
    refute Enum.any?(RunItems.owned_relics(run), &(&1.key == "BGOld Coin"))
    assert run.deck == ["b"]
  end

  test "Omamori leaves the physical Curse deck untouched by Cursed Key" do
    catalog = Spire.Content.BoardGame.Relics
    base = run()

    result =
      base
      |> RunItems.equip(catalog.fetch!("BGOmamori"))
      |> RunItems.equip(catalog.fetch!("BGCursed Key"))

    assert result.deck == base.deck
    assert result.decks.curse == base.decks.curse
  end

  test "immediate deck changes honor bottled copies and pick cardinality" do
    catalog = Spire.Content.BoardGame.Relics
    base = run(bottled: ["a"])

    cage = RunItems.equip(base, catalog.fetch!("BGEmpty Cage"))
    assert RunItems.legal_actions(cage) == [{:choose_run_cards, []}, {:choose_run_cards, ["b"]}]
    assert RunItems.step(cage, {:choose_run_cards, ["b"]}).deck == ["a"]

    astrolabe = RunItems.equip(base, catalog.fetch!("BGAstrolabe"))
    assert RunItems.legal_actions(astrolabe) == [{:choose_run_cards, ["a", "b"]}]

    pandora = RunItems.equip(base, catalog.fetch!("BGPandora's Box"))
    assert RunItems.legal_actions(pandora) == [{:choose_run_cards, ["b"]}]
    transformed = RunItems.step(pandora, {:choose_run_cards, ["b"]})
    assert ["a", replacement] = transformed.deck
    refute replacement == "b"
  end

  test "Enchiridion requires a claim while Orrery can skip each physical offer" do
    catalog = Spire.Content.BoardGame.Relics
    rare = RunItems.equip(run(), catalog.fetch!("BGEnchiridion"))
    assert RunItems.legal_actions(rare) == [{:claim_run_reward, 0}]

    normal = RunItems.equip(run(), catalog.fetch!("BGOrrery"))

    result =
      Enum.reduce(1..4, normal, fn _index, state ->
        assert :skip_run_reward in RunItems.legal_actions(state)
        RunItems.step(state, :skip_run_reward)
      end)

    assert RunItems.legal_actions(result) == []
    assert result.deck == normal.deck
  end

  test "combat item handoff retains the spent use and buys out of a physical hidden deck" do
    run =
      run(
        decks: %{
          relic: [
            Spire.Content.BoardGame.Relics.fetch!("BGOld Coin"),
            Relic.new("sale", Power.new("sale", []), price: q(:gold, 4))
          ]
        }
      )

    {state, _} = Spire.Resolver.resolve(run.state, Effect.gain_gold("p", q(:gold, 8)))
    relic = Spire.Content.BoardGame.Relics.fetch!("BGTheCourier")
    run = RunItems.equip(%{run | state: state}, relic)
    enemies = %{"e" => Actor.new(:enemy, 10, 10)}
    combat = RunItems.begin_combat(run, enemies, ["e"], %{"e" => Program.sequence([])})
    {combat, _} = Spire.Combat.start(combat)

    action = {:use_relic, Spire.PowerChange.item_key(:relic, relic.key)}
    assert Spire.Combat.preview(combat, action).status == :requires_run_choice
    {combat, _} = Spire.Combat.step(combat, action)
    assert Spire.Combat.legal_actions(combat) == []
    assert Spire.Codec.decode_combat(Spire.Codec.encode_combat(combat)) == combat

    run = RunItems.open_combat_item(run, combat)
    assert RunItems.legal_actions(run) == [{:select_item_deck, :relic}]
    run = RunItems.step(run, {:select_item_deck, :relic})
    assert run.pending.item.key == "sale"
    assert Spire.Codec.decode_run_items(Spire.Codec.encode_run_items(run)) == run
    run = RunItems.step(run, :buy_item)
    {run, combat} = RunItems.resume_combat_item(run, combat)
    assert State.actor!(combat.state, "p").gold == 4
    assert Enum.map(RunItems.owned_relics(run), & &1.key) == [relic.key, "sale"]
    refute action in Spire.Combat.legal_actions(combat)
    assert :end_turn in Spire.Combat.legal_actions(combat)
  end

  test "a handoff suspends the rest of a program until the purchased item resolves" do
    run = run(decks: %{relic: [Relic.new("sale", Power.new("sale", []), price: q(:gold, 1))]})
    run = put_in(run.state.actors["p"].gold, 1)
    enemies = %{"e" => Actor.new(:enemy, 10, 10)}
    combat = RunItems.begin_combat(run, enemies, ["e"], %{"e" => Program.sequence([])})
    {combat, _} = Spire.Combat.start(combat)
    handoff = Spire.RunItemHandoff.new("p", RunItemEffect.new(:courier))
    body = Program.sequence([handoff, Effect.gain_block("p", q(:block, 3))])
    {state, _} = Program.run(combat.state, body, combat: true, catalog: combat.catalog)
    waiting = %{combat | state: state}
    assert State.actor!(state, "p").block == 0
    assert Spire.Combat.legal_actions(waiting) == []
    assert Codec.decode_combat(Codec.encode_combat(waiting)) == waiting

    items =
      run
      |> RunItems.open_combat_item(waiting)
      |> RunItems.step({:select_item_deck, :relic})
      |> RunItems.step(:buy_item)

    {_, resumed} = RunItems.resume_combat_item(items, waiting)
    assert State.actor!(resumed.state, "p").block == 3
    assert resumed.state.reaction_continuations == []
    assert :end_turn in Spire.Combat.legal_actions(resumed)
  end

  test "Eggs upgrade only matching acquisitions and discard after three charges" do
    catalog = Spire.Content.BoardGame.Relics
    base = run()
    skill = Catalog.card!(base.catalog, "a")

    for {key, kind} <- [{"BGMolten Egg 2", :attack}, {"BGToxic Egg 2", :skill}] do
      card = %{skill | kind: kind, upgrade: %{skill.upgrade | kind: kind}}
      run = RunItems.equip(base, catalog.fetch!(key))
      run = RunItems.obtain_card(run, card.upgrade)
      assert run.relics[key].charges == 3

      run = Enum.reduce(1..3, run, fn _, run -> RunItems.obtain_card(run, card) end)
      refute Map.has_key?(run.relics, key)
      assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).key == "skill+"
    end
  end

  test "War Paint and Whetstone upgrade the starter copy before offering another" do
    catalog = Spire.Content.BoardGame.Relics

    for {key, kind, tag} <- [
          {"BGWar Paint", :skill, :starter_defend},
          {"BGWhetstone", :attack, :starter_strike}
        ] do
      state = State.new(%{"p" => Actor.new(:player, 10, 10)})
      upgraded = Card.new("upgraded", q(:energy, 0), kind, Program.sequence([]))

      starter =
        Card.new("starter", q(:energy, 1), kind, Program.sequence([]),
          upgrade: upgraded,
          tags: [tag]
        )

      other = Card.new("other", q(:energy, 1), kind, Program.sequence([]), upgrade: upgraded)
      cards = Catalog.new([starter, other, upgraded], %{"a" => "starter", "b" => "other"})
      relic = catalog.fetch!(key)
      run = RunItems.new(state, "p", cards, ["a", "b"], decks: %{relic: []})
      run = RunItems.equip(run, relic, :relic)
      run = RunItems.activate(run, key)
      assert Catalog.card!(run.catalog, "a").key == "upgraded"
      assert RunItems.legal_actions(run) == [{:choose_run_cards, ["b"]}]
      assert run.decks.relic == []
      run = RunItems.step(run, {:choose_run_cards, ["b"]})
      assert Catalog.card!(run.catalog, "b").key == "upgraded"
      refute Map.has_key?(run.relics, key)
      assert run.decks.relic == [relic]
    end
  end

  test "Wing Boots spend physical charges and Secret Portal hands back a higher room" do
    catalog = Spire.Content.BoardGame.Relics
    key = "BGWingedGreaves"
    run = RunItems.equip(run(), catalog.fetch!(key))

    run =
      Enum.reduce(1..3, run, fn _, run ->
        assert RunItems.can_ignore_path?(run, key)
        RunItems.spend_path_charge(run, key)
      end)

    refute RunItems.can_ignore_path?(run, key)
    refute Map.has_key?(run.relics, key)

    run =
      run
      |> RunItems.room_targets(["elite", "campfire"])
      |> RunItems.equip(catalog.fetch!("BGSecretPortalRelic"))

    assert RunItems.legal_actions(run) == [{:jump_room, "elite"}, {:jump_room, "campfire"}]
    assert RunItems.step(run, {:jump_room, "campfire"}).room_jump == "campfire"
  end

  test "Calling Bell gains the Curse only after its three separate relic offers" do
    catalog = Spire.Content.BoardGame.Relics
    bell = catalog.fetch!("BGCalling Bell")
    house = catalog.fetch!("BGTiny House")

    decks = %{
      boss: [bell, house],
      relic: Enum.map(["BGAnchor", "BGLantern", "BGGoldenEye"], &catalog.fetch!/1),
      curse: [Card.new("curse", q(:energy, 0), :curse, Program.sequence([]))]
    }

    run =
      run(decks: decks)
      |> RunItems.resolve_effects([RunItemEffect.new(:boss_offer, q(:count, 1))])
      |> RunItems.step({:claim_run_reward, 0})

    run =
      Enum.reduce(1..3, run, fn _, run ->
        assert length(run.deck) == 2
        assert run.decks.boss == [house]
        checkpoint = Codec.decode_run_items(Codec.encode_run_items(run))
        assert checkpoint == run
        RunItems.step(checkpoint, {:claim_run_reward, 0})
      end)

    assert Enum.map(RunItems.owned_relics(run), & &1.key) == [
             "BGAnchor",
             "BGLantern",
             "BGGoldenEye"
           ]

    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).kind == :curse
    assert run.decks.boss == [house, bell]
  end

  test "Tiny House resolves all four reward decisions without retaining the relic" do
    catalog = Spire.Content.BoardGame.Relics
    run = run()
    potion = Spire.Content.BoardGame.Potions.fetch!("BGEnergy Potion")
    run = %{run | state: Spire.PotionInventory.put_deck(run.state, [potion])}
    run = RunItems.equip(run, catalog.fetch!("BGTiny House"))
    run = RunItems.step(run, :skip_run_reward)
    assert {:claim_potion_offer, 0} in RunItems.legal_actions(run)
    run = RunItems.step(run, {:claim_potion_offer, 0})
    run = RunItems.step(run, :claim_gold)
    run = RunItems.step(run, {:choose_run_cards, ["a"]})
    assert State.actor!(run.state, "p").gold == 3
    assert Catalog.card!(run.catalog, "a").key == "skill+"
    assert Spire.PotionInventory.get(run.state, "p").items == [potion]
    assert RunItems.owned_relics(run) == []
  end

  test "Event dice share adjustable relics and consume Gambler's Brew only on lock" do
    run = RunItems.equip(run(), Spire.Content.BoardGame.Relics.fetch!("BGToolbox"))
    brew = Spire.Content.BoardGame.Potions.fetch!("BGGamblersBrew")
    inventory = Spire.PotionInventory.for_ascension([brew], 4)
    run = %{run | state: Spire.PotionInventory.put(run.state, "p", inventory)}
    run = run |> RunItems.enter_event() |> RunItems.roll_event_die()

    assert {:die_control, Spire.PowerChange.item_key(:relic, "BGToolbox"), nil} in RunItems.legal_actions(
             run
           )

    target = Enum.find(1..6, &(&1 != run.state.die.face))
    run = RunItems.step(run, {:die_control, "@potion-die/0", target})
    assert Spire.PotionInventory.get(run.state, "p").items == [brew]
    assert Spire.Codec.decode_run_items(Spire.Codec.encode_run_items(run)) == run
    run = RunItems.step(run, :lock_event_die)
    assert run.state.die.locked and run.state.die.face == target
    assert Spire.PotionInventory.get(run.state, "p").items == []
  end

  test "Gambler's Brew cannot reselect the tentative Event die face" do
    run = run()
    brew = Spire.Content.BoardGame.Potions.fetch!("BGGamblersBrew")
    inventory = Spire.PotionInventory.for_ascension([brew], 4)
    run = put_in(run.state.rng, Spire.RNG.new(1))
    run = %{run | state: Spire.PotionInventory.put(run.state, "p", inventory)}
    run = run |> RunItems.enter_event() |> RunItems.roll_event_die()
    source = "@potion-die/0"

    run = RunItems.step(run, {:die_control, source, 6})
    assert run.state.die.face == 6
    assert run.state.die.pending == source
    actions = RunItems.legal_actions(run)
    refute {:die_control, source, 6} in actions
    assert Enum.all?(1..5, &({:die_control, source, &1} in actions))
    assert :lock_event_die in actions
  end

  test "Golden Tickets return to normal rewards while unpicked rare copies return to their own deck" do
    base = run()
    rare = %{Catalog.card!(base.catalog, "a") | key: "rare"}
    run = %{base | decks: %{normal: [:golden_ticket], rare: [rare]}}
    orrery = Spire.Content.BoardGame.Relics.fetch!("BGOrrery")
    run = RunItems.equip(run, orrery)
    assert run.pending.sources == [:rare]
    assert Spire.Codec.decode_run_items(Spire.Codec.encode_run_items(run)) == run
    assert run.decks.normal == [:golden_ticket]
    assert run.decks.rare == []
    run = RunItems.step(run, :skip_run_reward)
    assert run.pending.cards == [rare]
    run = RunItems.step(run, {:claim_run_reward, 0})
    assert run.pending == nil
    assert run.decks.rare == []
    assert run.decks.normal == [:golden_ticket]
  end

  test "Courier can clear a full belt by resolving a combat-only potion before claiming the purchase" do
    potions = Spire.Content.BoardGame.Potions
    courier = Spire.Content.BoardGame.Relics.fetch!("BGTheCourier")
    fire = potions.fetch!("BGFire Potion")
    energy = potions.fetch!("BGEnergy Potion")
    swift = potions.fetch!("BGSwift Potion")
    base = run()
    {state, _} = Spire.Resolver.resolve(base.state, Effect.gain_gold("p", q(:gold, 6)))

    state =
      state
      |> Spire.PotionInventory.put("p", Spire.PotionInventory.new([fire, energy], 2))
      |> Spire.PotionInventory.put_deck([swift])

    run = RunItems.equip(%{base | state: state}, courier)
    enemies = %{"e" => Actor.new(:enemy, 10, 10)}
    combat = RunItems.begin_combat(run, enemies, ["e"], %{"e" => Program.sequence([])})
    {combat, _} = Spire.Combat.start(combat)

    {combat, _} =
      Spire.Combat.step(combat, {:use_relic, Spire.PowerChange.item_key(:relic, courier.key)})

    run = RunItems.open_combat_item(run, combat)

    {run, combat, _} = RunItems.step_combat_item(run, combat, {:select_item_deck, :potion})
    {run, combat, _} = RunItems.step_combat_item(run, combat, :buy_item)
    assert {:use_potion, 0} in RunItems.combat_item_actions(run, combat)
    {run, combat, _} = RunItems.step_combat_item(run, combat, {:use_potion, 0})
    assert RunItems.combat_item_actions(run, combat) == [{:choose_enemy, "e"}]
    {run, combat, _} = RunItems.step_combat_item(run, combat, {:choose_enemy, "e"})
    {run, combat, _} = RunItems.step_combat_item(run, combat, {:claim_potion_offer, 0})
    {_run, combat} = RunItems.resume_combat_item(run, combat)

    assert State.actor!(combat.state, "e").hp == 6
    assert State.actor!(combat.state, "p").gold == 4
    assert Spire.PotionInventory.get(combat.state, "p").items == [energy, swift]
    assert combat.state.potion_deck == [fire]
  end

  test "run item and shared combat choices round-trip in the same action schema" do
    actions = [
      :buy_item,
      :skip_item_purchase,
      :claim_gold,
      :skip_run_reward,
      :lock_event_die,
      {:select_item_deck, :potion},
      {:claim_run_reward, 0},
      {:choose_run_cards, ["b"]},
      {:jump_room, "elite"},
      {:use_potion, 0},
      {:die_control, "chip", nil},
      {:choose_enemy, "e"}
    ]

    for action <- actions do
      assert Spire.Codec.decode_run_item_action(Spire.Codec.encode_run_item_action(action)) ==
               action
    end
  end

  defp q(unit, count), do: Quantity.literal(unit, count)
end
