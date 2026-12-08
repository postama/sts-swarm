defmodule Spire.RunTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Neow, Run, RunEventDefinition, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.{Cards, Relics}
  alias Spire.RunMap.Room

  defp assert_observed_consequence(run, action) do
    assert Spire.Consequence.preview(run, action) ==
             Spire.ObservedConsequence.preview(run, action)
  end

  defp items do
    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike, strike.upgrade], %{"a" => strike.key})
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    RunItems.new(state, "p", catalog, ["a"])
  end

  defp room(key, row, kind, options \\ []) do
    struct!(Room, [key: key, row: row, kind: kind] ++ options)
  end

  defp run(rooms, paths, options) do
    start = hd(rooms).key
    Run.new(items(), %{exordium: RunMap.new(rooms, paths, start)}, options)
  end

  test "run observations show unvisited tokens and conceal encounter deck order" do
    start = room("start", 0, :campfire)
    token = room("middle", 1, :elite, token: true)
    paths = [{"start", "middle"}]

    first = run([start, token], paths, seed: 13)
    second = run([start, token], paths, seed: 91)

    assert first.rng != second.rng
    assert first.encounter_decks != second.encounter_decks
    assert Run.observe(first) == Run.observe(second)
    assert [_, %{key: "middle", kind: :elite}] = Run.observe(first).map.rooms

    arrive = fn run -> run |> Run.step({:enter_room, "start"}) |> Run.step(:rest) end
    first = arrive.(first)
    second = arrive.(second)
    assert Run.observe(first) == Run.observe(second)

    preview = Run.preview(first, {:enter_room, "middle"})
    assert preview == Run.preview(second, {:enter_room, "middle"})

    assert Run.observe(Run.step(first, {:enter_room, "middle"})).room == :elite
  end

  test "ascension preserves supplied starting damage and applies its HP penalties" do
    injured = put_in(items().state.actors["p"].hp, 6)
    map = RunMap.new([room("rest", 0, :campfire)], [], "rest")

    for {ascension, hp, maximum} <- [{0, 6, 12}, {2, 6, 11}, {9, 5, 11}] do
      run = Run.new(injured, %{exordium: map}, ascension: ascension)
      assert %{hp: ^hp, max_hp: ^maximum} = State.actor!(run.items.state, "p")
    end
  end

  test "Blood Potion can heal after victory with or without a pending potion reward" do
    potion = Spire.Content.BoardGame.Potions.fetch!("BGBloodPotion")

    run =
      [room("start", 0, :combat)]
      |> run([], encounter_decks: %{exordium: %{first: ["BGCultist"]}})
      |> Run.step({:enter_room, "start"})
      |> Run.step(:begin_combat)

    state =
      run.combat.state
      |> put_in([Access.key(:actors), "p", Access.key(:hp)], 1)
      |> put_in([Access.key(:actors), "@enemy/0", Access.key(:hp)], 0)
      |> Spire.PotionInventory.put("p", Spire.PotionInventory.new([potion]))

    for offers <- [[], [potion]] do
      combat = %{run.combat | phase: :won, state: %{state | potion_offers: %{"p" => offers}}}
      branch = %{run | combat: combat}
      assert {:combat, {:use_potion, 0}} in Run.legal_actions(branch)
      after_combat = branch |> Run.step({:combat, {:use_potion, 0}}) |> Run.step(:finish_combat)
      assert State.actor!(after_combat.items.state, "p").hp > 0
    end
  end

  test "scheduler draws only the current encounter and starts it reproducibly" do
    run =
      [room("start", 0, :combat)]
      |> run([],
        seed: 12,
        encounter_decks: %{exordium: %{combat: ["BGCultist", "BGNotRevealed"]}}
      )
      |> Run.step({:enter_room, "start"})

    assert Run.legal_actions(run) == [:begin_combat]
    first = Run.step(run, :begin_combat)
    second = Run.step(run, :begin_combat)
    assert first == second
    assert Run.observe(first).combat.enemy_order == ["@enemy/0"]
    assert first.encounter_decks.exordium.combat == ["BGNotRevealed"]
    refute inspect(Run.observe(first)) =~ "BGNotRevealed"
  end

  test "finished regular encounters cycle while the first encounter deck stays separate" do
    decks = %{exordium: %{first: ["BGCultist"], combat: ["BoardGame:Cultist and Louse"]}}
    rooms = [room("first", 0, :combat), room("next", 1, :combat)]
    run = run(rooms, [{"first", "next"}], encounter_decks: decks)
    run = run |> Run.step({:enter_room, "first"}) |> Run.step(:begin_combat)
    assert run.encounter_decks.exordium.first == []
    assert run.encounter_decks.exordium.combat == decks.exordium.combat

    run = Run.step(%{run | combat: %{run.combat | phase: :won}}, :finish_combat)
    assert run.encounter_decks.exordium.first == []

    run =
      Enum.reduce([:normal, :gold], run, fn kind, run -> Run.step(run, {:skip_reward, kind}) end)

    run = run |> Run.step({:enter_room, "next"}) |> Run.step(:begin_combat)
    assert run.encounter_decks.exordium.combat == []
    run = Run.step(%{run | combat: %{run.combat | phase: :won}}, :finish_combat)
    assert run.encounter_decks.exordium.combat == decks.exordium.combat
  end

  test "a campfire spends one action on a specific physical card or three HP" do
    run =
      [room("start", 0, :campfire), room("next", 1, :boss)]
      |> run([{"start", "next"}], [])
      |> Run.step({:enter_room, "start"})

    injured = put_in(run.items.state.actors["p"].hp, 5)
    assert Run.legal_actions(injured) == [:rest, {:smith, "a"}]
    assert_observed_consequence(injured, :rest)
    assert_observed_consequence(injured, {:smith, "a"})
    healed = Run.step(injured, :rest)
    preview = Run.preview(injured, :rest)
    assert preview.observation == Run.observe(healed)
    assert [%{op: :resource_change, resource: :hp}] = preview.trace
    assert State.actor!(healed.items.state, "p").hp == 8
    assert Run.legal_actions(healed) == [{:enter_room, "next"}]
    assert_raise ArgumentError, fn -> Run.step(healed, {:smith, "a"}) end

    upgraded = Run.step(injured, {:smith, "a"})
    assert Catalog.card!(upgraded.items.catalog, "a").key == "BGStrike_R+"
    assert State.actor!(upgraded.items.state, "p").hp == 5
  end

  test "claiming or skipping a visible reward stops preview before the next pack" do
    run = run([room("start", 0, :campfire)], [], [])
    cards = Enum.map(["BGAnger", "BGCleave", "BGPommel Strike", "BGBash"], &Cards.fetch!/1)
    run = %{run | rewards: Spire.RunRewards.new(normal: 2)}
    run = put_in(run.items.decks[:normal], cards)
    revealed = Run.step(run, {:reveal_reward, :normal})

    for action <- [{:claim_reward, :normal, {:claim_run_reward, 0}}, {:skip_reward, :normal}] do
      assert_observed_consequence(revealed, action)
      preview = Run.preview(revealed, action)
      assert preview.observation == Run.observe(revealed)
      assert preview.blocked_effect == %{op: :reward_reveal}
      assert Run.step(revealed, action).items.pending.packs == 1
    end
  end

  test "Fairy in a Bottle saves the player from lethal Event HP loss" do
    potion = Spire.Content.BoardGame.Potions.fetch!("BGFairyPotion")
    base = run([room("start", 0, :campfire)], [], [])
    state = put_in(base.items.state.actors["p"].hp, 1).items.state
    state = Spire.PotionInventory.put(state, "p", Spire.PotionInventory.new([potion]))
    items = %{base.items | state: state}

    script = Spire.RunEvent.script("fatal-event", [Spire.RunEventDefinition.rule(:lose_hp, 2)])
    assert {:done, _, survived, _} = Spire.RunEvent.advance(script, items, base.rng)
    assert State.actor!(survived.state, "p").hp == 2
    assert Spire.PotionInventory.get(survived.state, "p").items == []
  end

  test "Merchant previews resolve visible transactions without exposing the remaining decks" do
    normal = Enum.map(["BGAnger", "BGCleave", "BGPommel Strike"], &Cards.fetch!/1)
    relics = [Spire.Content.BoardGame.Relics.fetch!("BGRegal Pillow")]
    shop = RunMap.new([room("shop", 0, :shop)], [], "shop")

    enter = fn tail ->
      items = items()
      items = put_in(items.state.actors["p"].gold, 10)
      items = %{items | decks: %{normal: normal ++ tail, relic: relics}}
      items |> Run.new(%{exordium: shop}) |> Run.step({:enter_room, "shop"})
    end

    tail = Enum.map(["BGShrug It Off", "BGHeadbutt"], &Cards.fetch!/1)
    run = enter.(tail)
    other = enter.(Enum.reverse(tail))
    assert Run.observe(run) == Run.observe(other)

    for action <- [{:buy_shop_item, 0}, {:shop_remove, "a"}] do
      assert_observed_consequence(run, {:shop, action})
      preview = Run.preview(run, {:shop, action})
      assert preview == Run.preview(other, {:shop, action})
      assert preview.observation == Run.observe(Run.step(run, {:shop, action}))
      assert [%{op: :resource_change, resource: :gold}] = preview.trace
    end

    assert Run.preview(run, {:shop, {:buy_shop_item, 3}}).blocked_effect ==
             %{op: :relic_acquisition}
  end

  test "Ascension starts with its HP, Curse and potion limit modifiers" do
    run = run([room("first", 0, :combat)], [], ascension: 9)
    assert %{hp: 10, max_hp: 11} = State.actor!(run.items.state, "p")
    assert %{limit: 2} = Spire.PotionInventory.get(run.items.state, "p")
    assert [bane, "a"] = run.items.deck
    assert Catalog.card!(run.items.catalog, run.items.state, bane).key == "BGAscendersBane"
  end

  test "Act transitions heal by the Ascension rule and preserve the rare deck" do
    map = RunMap.new([room("first", 0, :boss)], [], "first")
    strike = Cards.fetch!("BGStrike_R")

    for {level, expected} <- [{0, 12}, {6, 7}] do
      items = %{items() | decks: %{normal: [strike], rare: [:fixture]}}
      run = Run.new(items, %{exordium: map, city: map}, ascension: level)
      run = put_in(run.items.state.actors["p"].hp, 3)
      run = Run.step(%{run | phase: :boss_defeated}, :advance_region)
      assert Run.observe(run).region == :city
      assert Run.observe(run).position == nil
      assert State.actor!(run.items.state, "p").hp == expected
      assert run.items.decks.rare == [:fixture]
    end
  end

  test "Recall and Sapphire each replace their room's ordinary benefit" do
    relic = Spire.Content.BoardGame.Relics.fetch!("BGRegal Pillow")

    map =
      RunMap.new(
        [room("first", 0, :campfire), room("second", 1, :treasure)],
        [{"first", "second"}],
        "first"
      )

    run =
      Run.new(%{items() | decks: %{relic: [relic]}}, %{exordium: map}, act_four_unlocked: true)
      |> Run.step({:enter_room, "first"})
      |> Run.step(:recall)
      |> Run.step({:enter_room, "second"})
      |> Run.step({:reveal_reward, :relic})
      |> Run.step(:claim_sapphire)

    assert Run.observe(run).act_keys == [:ruby, :sapphire]
    assert run.items.decks.relic == [relic]
    assert RunItems.owned_relics(run.items) == []
    refute :claim_sapphire in Run.legal_actions(run)
  end

  test "Burning Elite shuffles two temporary Burns before drawing the opening hand" do
    run =
      [room("first", 0, :elite, burning: true)]
      |> run([],
        act_four_unlocked: true,
        encounter_decks: %{exordium: %{elite: ["BoardGame:Gremlin Nob"]}}
      )
      |> Run.step({:enter_room, "first"})
      |> Run.step(:begin_combat)

    hand = State.zones!(run.combat.state, "p").hand

    assert Enum.count(
             hand,
             &(Catalog.card!(run.combat.catalog, run.combat.state, &1).key == "BGBurn")
           ) == 2

    assert run.items.deck == ["a"]

    state = run.combat.state
    supply = State.zones!(state, "p").supply
    assert length(supply) == 44

    gain =
      Spire.CardSupply.new("p", Cards.Slimed.base(), Spire.Quantity.literal(:count, 1), :discard)

    {state, trace} = Spire.CardSupply.resolve(state, gain, run.combat.catalog)
    assert [copy] = trace.copies
    assert copy in supply
    assert Catalog.card!(run.combat.catalog, state, copy).key == "BGSlimed"
    assert length(State.zones!(state, "p").supply) == 43
  end

  test "the fixed Act IV route requires all three keys after Act III" do
    map = RunMap.new([room("first", 0, :boss)], [], "first")

    run =
      Run.new(items(), %{exordium: map, beyond: map},
        act_four_unlocked: true,
        act_keys: [:ruby, :sapphire]
      )

    run = %{run | region: :beyond, phase: :boss_defeated}
    refute :advance_region in Run.legal_actions(run)

    run =
      %{run | act_keys: [:emerald, :ruby, :sapphire]}
      |> Run.step(:advance_region)
      |> Run.step({:enter_room, "act4_rest"})

    assert Run.observe(run).region == :ending
    assert Run.observe(run).room == :campfire
  end

  test "solo setup resolves the first card choice and exposes only one Neow offer" do
    map = RunMap.new([room("first", 0, :combat)], [], "first")
    run = Run.board_game(items(), %{exordium: map}, :ironclad, seed: 17)
    assert State.actor!(run.items.state, "p").gold == 5
    assert Map.has_key?(run.items.relics, "BoardGame:BGTheDieRelic")
    assert length(Neow.pool(false)) == 14
    assert length(Neow.pool(true)) == 20
    assert length(Run.observe(run).opening.options) == 3
    refute Enum.any?(Run.legal_actions(run), &match?({:neow, _}, &1))
    refute {:enter_room, "first"} in Run.legal_actions(run)

    selected = Run.step(run, {:item, :skip_run_reward})
    assert Run.observe(selected).opening == Run.observe(run).opening
    assert selected == Run.step(run, {:item, :skip_run_reward})
    assert Enum.all?([1, 2], &({:neow, Integer.to_string(&1)} in Run.legal_actions(selected)))
  end

  test "Neow's opening Gold makes the relic blessing affordable in a solo run" do
    map = RunMap.new([room("first", 0, :combat)], [], "first")
    relic = Relics.fetch!("BGRegal Pillow")
    items = %{items() | decks: %{relic: [relic]}}
    run = Run.board_game(items, %{exordium: map}, :ironclad, seed: 1, neow: true)
    action = {:neow, "3"}

    assert State.actor!(run.items.state, "p").gold == 5
    after_red = Run.step(run, {:item, :skip_run_reward})
    assert action in Run.legal_actions(after_red)

    short_gold = put_in(after_red.items.state.actors["p"].gold, 2)
    assert Enum.any?(Run.observe(short_gold).opening.options, &(&1.key == "3"))
    refute action in Run.legal_actions(short_gold)

    offered = Run.step(after_red, action)
    assert State.actor!(offered.items.state, "p").gold == 5

    paid = Run.step(offered, {:item, {:claim_run_reward, 0}})
    assert relic in RunItems.owned_relics(paid.items)
    assert State.actor!(paid.items.state, "p").gold == 2
  end

  test "Neow Option 3 effects use printed order and amounts" do
    for {card, effects} <- [
          {"-= -r D!", [rare_offer: 3, lose_hp: 2]},
          {"-r -t 3T", [transform_cards: 2, lose_hp: 3]},
          {"-P -c G%", [gain_relic: 1, lose_gold: 3]},
          {"-r -P CW", [gain_gold: 5, normal_packs: 1, gain_curses: 1]}
        ] do
      option = List.last(Neow.definition(card).options)
      assert option.effects == Enum.map(effects, fn {op, n} -> RunEventDefinition.rule(op, n) end)
    end
  end

  test "Neow resolves the selected blessing before drawing its Curse" do
    map = RunMap.new([room("first", 0, :combat)], [], "first")
    curse = Cards.fetch!("BGInjury")
    pillow = Relics.fetch!("BGRegal Pillow")
    omamori = Relics.fetch!("BGOmamori")
    item_decks = %{normal: [Cards.fetch!("BGAnger")], relic: [pillow], curse: [curse]}

    run =
      Run.new(%{items() | decks: item_decks}, %{exordium: map},
        neow: true,
        seed: 11,
        encounter_decks: %{exordium: %{}},
        event_decks: %{exordium: []}
      )
      |> Run.step({:item, :skip_run_reward})

    action = {:neow, "3"}
    offered = Run.step(run, action)
    with_other_curse = put_in(run.items.decks[:curse], [Cards.fetch!("BGParasite")])
    assert Run.observe(offered) == Run.observe(Run.step(with_other_curse, action))
    assert offered.items.decks.curse == [curse]

    chosen = Run.step(offered, {:item, {:claim_run_reward, 0}})
    assert chosen.items.decks.curse == []
    assert RunItems.owned_relics(chosen.items) == [pillow]
    copy = List.last(chosen.items.deck)
    assert Catalog.card!(chosen.items.catalog, chosen.items.state, copy) == curse

    protected =
      put_in(run.items.decks[:relic], [omamori])
      |> Run.step(action)
      |> Run.step({:item, {:claim_run_reward, 0}})

    assert RunItems.owned_relics(protected.items) == [omamori]
    assert protected.items.decks.curse == [curse]
    assert protected.items.deck == run.items.deck
  end
end
