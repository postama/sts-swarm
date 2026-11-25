defmodule Spire.RunItemsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, CardFilter, Catalog, Effect, Power, Program, Quantity, Relic}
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

    run = RunItems.equip(run(), relic)
    card = Catalog.card!(run.catalog, "a")
    run = RunItems.obtain_card(run, card)
    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).key == "skill+"
    assert RunItems.owned_relics(run) == []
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
    request = Spire.RunItemHandoff.new(Target.relative(:self), RunItemEffect.new(:courier))
    active = Relic.active(request, max_per_combat: 1)
    relic = Relic.new("action", Power.new("action", [], active: active))
    run = RunItems.equip(%{run | state: state}, relic)
    enemies = %{"e" => Actor.new(:enemy, 10, 10)}
    combat = RunItems.begin_combat(run, enemies, ["e"], %{"e" => Program.sequence([])})
    {combat, _} = Spire.Combat.start(combat)

    action = {:use_relic, Spire.PowerChange.item_key(:relic, "action")}
    assert Spire.Combat.preview(combat, action).status == :requires_run_choice
    {combat, _} = Spire.Combat.step(combat, action)
    assert Spire.Combat.legal_actions(combat) == []
    assert Spire.Codec.decode_combat(Spire.Codec.encode_combat(combat)) == combat

    run = RunItems.open_combat_item(run, combat)
    assert RunItems.legal_actions(run) == [{:select_item_deck, :relic}]
    run = RunItems.step(run, {:select_item_deck, :relic})
    assert run.pending.item.key == "sale"
    run = RunItems.step(run, :buy_item)
    {run, combat} = RunItems.resume_combat_item(run, combat)
    assert State.actor!(combat.state, "p").gold == 4
    assert Enum.map(RunItems.owned_relics(run), & &1.key) == ["action", "sale"]
    refute action in Spire.Combat.legal_actions(combat)
    assert :end_turn in Spire.Combat.legal_actions(combat)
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
      run = RunItems.new(state, "p", cards, ["a", "b"]) |> RunItems.equip(catalog.fetch!(key))
      run = RunItems.activate(run, key)
      assert Catalog.card!(run.catalog, "a").key == "upgraded"
      assert RunItems.legal_actions(run) == [{:choose_run_cards, ["b"]}]
      run = RunItems.step(run, {:choose_run_cards, ["b"]})
      assert Catalog.card!(run.catalog, "b").key == "upgraded"
      refute Map.has_key?(run.relics, key)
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

    decks = %{
      relic: Enum.map(["BGAnchor", "BGLantern", "BGGoldenEye"], &catalog.fetch!/1),
      curse: [Card.new("curse", q(:energy, 0), :curse, Program.sequence([]))]
    }

    run = RunItems.equip(run(decks: decks), catalog.fetch!("BGCalling Bell"))

    run =
      Enum.reduce(1..3, run, fn _, run ->
        assert length(run.deck) == 2
        RunItems.step(run, {:claim_run_reward, 0})
      end)

    assert Enum.map(RunItems.owned_relics(run), & &1.key) == [
             "BGAnchor",
             "BGLantern",
             "BGGoldenEye"
           ]

    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).kind == :curse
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

  defp q(unit, count), do: Quantity.literal(unit, count)
end
