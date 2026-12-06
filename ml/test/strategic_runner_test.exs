defmodule SpireML.StrategicRunnerTest do
  use ExUnit.Case, async: true
  alias Spire.{Card, Catalog, EnemySelection, PotionInventory, Program, Quantity, RNG}
  alias Spire.{Codec, Neow, Run, RunEvent, RunEventDefinition, RunItems, RunMap, RunRewards}
  alias Spire.{State, Target}
  alias Spire.Content.BoardGame.{Cards, Events, Potions, Relics}
  alias SpireML.Scenario
  alias SpireML.Strategic.{Analytics, Model, Runner}

  @acts ~w(exordium city beyond)
  @search [simulations: 1, depth: 2]

  test "room rewards auto-claim gold and reveal in sorted order before offering claim or skip" do
    run = reward_menu()
    run = %{run | rewards: RunRewards.new(relic: 1, normal: 1, gold: 2)}

    assert %{actions: [{:claim_reward, :gold}], previews: [_]} = Runner.frame(run)
    run = Run.step(run, {:claim_reward, :gold})
    assert %{actions: [{:reveal_reward, :normal}], previews: [_]} = Runner.frame(run)
    run = Run.step(run, {:reveal_reward, :normal})
    assert %{actions: [{:reveal_reward, :relic}], previews: [_]} = Runner.frame(run)
    run = Run.step(run, {:reveal_reward, :relic})

    actions = Runner.frame(run).actions

    for kind <- [:normal, :relic] do
      assert {:claim_reward, kind, {:claim_run_reward, 0}} in actions
      assert {:skip_reward, kind} in actions
    end
  end

  test "item rewards auto-claim gold and reveal the encounter offer" do
    run = reward_menu()
    run = %{run | items: %{run.items | encounter_gold: 2, encounter_items: [:relic, :normal]}}

    assert %{actions: [{:item, :claim_gold}], previews: [_]} = Runner.frame(run)
    run = Run.step(run, {:item, :claim_gold})
    reveal = {:item, {:reveal_encounter_reward, :normal}}
    assert %{actions: [^reveal], previews: [_]} = Runner.frame(run)
    run = Run.step(run, reveal)

    actions = Runner.frame(run).actions
    assert {:item, {:claim_run_reward, 0}} in actions
    assert {:item, :skip_run_reward} in actions
  end

  test "analytics counts upgraded card offers once and keeps consumed relic acquisitions" do
    run = reward_menu()
    strike = Cards.fetch!("BGStrike_R")
    defend = Cards.fetch!("BGDefend_R")
    old_coin = Relics.fetch!("BGOld Coin")
    items = %{run.items | decks: %{normal: [strike.upgrade, defend, strike], relic: [old_coin]}}

    run = %{run | items: items, rewards: RunRewards.new(upgraded_normal: 1, relic: 1)}

    result =
      run_analytics(run, 4, fn
        _, {:claim_reward, _, {:claim_run_reward, 0}} -> 2
        _, _ -> 1
      end)

    assert result.analytics.cards == %{strike.key => [2, 1, 0], defend.key => [1, 0, 0]}
    assert result.analytics.relics == [old_coin.key]
    refute old_coin.key in result.final_run.items.order

    assert result.final_run.items ==
             result.final_run.items |> Codec.encode_run_items() |> Codec.decode_run_items()

    assert result.analytics.killed_by == nil
  end

  test "analytics counts shop stock, a purchase and removal, and both campfire choices" do
    run = reward_menu()
    card = Cards.fetch!("BGAnger")

    rooms =
      for {key, row, kind} <- [
            {"start", 0, :combat},
            {"shop", 1, :shop},
            {"smith", 2, :campfire},
            {"rest", 3, :campfire}
          ],
          do: %RunMap.Room{key: key, row: row, kind: kind}

    map = RunMap.new(rooms, [{"start", "shop"}, {"shop", "smith"}, {"smith", "rest"}], "start")
    state = run.items.state
    actor = %{State.actor!(state, run.items.owner) | gold: 5, hp: 1}
    state = State.put_actor(%{state | potion_deck: []}, run.items.owner, actor)
    items = %{run.items | state: state, decks: %{normal: [card], relic: []}}
    run = %{run | items: items, maps: Map.put(run.maps, :exordium, map)}

    result =
      run_analytics(run, 9, fn
        _, {:shop, {:buy_shop_item, _}} -> 4
        _, {:shop, {:shop_remove, _}} -> 3
        %{position: "rest"}, {:smith, _} -> 0
        _, {:smith, _} -> 2
        _, _ -> 1
      end)

    assert result.analytics.cards == %{card.key => [1, 1, 0], "BGStrike_R" => [0, 0, 1]}
    assert result.analytics.shops == [1, 1]
    assert result.analytics.campfire == [1, 1]
    assert result.analytics.relics == []
  end

  test "analytics counts elite visits and wins from the settled combat" do
    {run, rng} = fast_campaign()
    run = put_in(run.maps.exordium.rooms["start"].kind, :elite)
    result = Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), 400)

    assert result.analytics.elites == [1, 1]
    assert result.analytics.killed_by == nil
  end

  test "analytics counts new copies on restock and preserves existing offer counts" do
    run = reward_menu()
    card = Cards.fetch!("BGAnger")
    offer = %{source: :normal, item: card, price: 2}
    state = run.items.state
    actor = %{State.actor!(state, run.items.owner) | gold: 4}
    run = put_in(run.items.state, State.put_actor(state, run.items.owner, actor))
    run = %{run | phase: :room, shop: %Spire.Merchant{stock: [offer]}}
    restocked = put_in(run.shop.stock, [offer, offer])
    analytics = Analytics.record(Analytics.start(run), run, :restock, restocked)
    assert analytics.cards == %{card.key => [2, 0, 0]}

    buy = {:shop, {:buy_shop_item, 0}}

    {_, analytics} =
      Enum.reduce(1..2, {restocked, analytics}, fn _, {before, analytics} ->
        next = Run.step(before, buy)
        {next, Analytics.record(analytics, before, buy, next)}
      end)

    assert analytics.cards == %{card.key => [2, 2, 0]}
  end

  test "analytics counts upgrades from events, Neow, relics and encounter rewards" do
    run = reward_menu()
    strike = Cards.fetch!("BGStrike_R")
    items = RunItems.obtain_card(run.items, strike)
    local_copy = List.last(items.deck)
    choice = {:item, {:choose_run_cards, [local_copy]}}

    {event, _} = RunEvent.reveal(Events.fetch!("BGUpgrade Shrine"), items, run.rng)
    {opening, _} = RunEvent.reveal(Neow.definition("-u -r DX"), items, run.rng)
    whetstone = RunItems.equip(items, Relics.fetch!("BGWhetstone"))

    for {initial, actions, count} <- [
          {%{run | items: items, event: event, phase: :event}, [{:event, "sacrifice"}], 2},
          {%{run | items: items, opening: opening, phase: :opening_choice},
           [{:neow, "1"}, choice], 1},
          {%{run | items: whetstone}, [{:activate_relic, "BGWhetstone"}, choice], 2},
          {%{run | items: items, rewards: RunRewards.new(upgrade: 1)},
           [
             {:reveal_reward, :upgrade},
             {:claim_reward, :upgrade, {:choose_run_cards, [local_copy]}}
           ], 1}
        ] do
      {_next, analytics} =
        Enum.reduce(actions, {initial, Analytics.start(initial)}, fn action,
                                                                     {before, analytics} ->
          assert action in Run.legal_actions(before)
          next = Run.step(before, action)
          {next, Analytics.record(analytics, before, action, next)}
        end)

      assert analytics.cards == %{strike.key => [0, 0, count]}
    end
  end

  test "a chosen Event die face commits without reopening the tentative face menu" do
    {run, rng} = fast_campaign()

    run = %{
      run
      | phase: :travel,
        position: "start",
        opening: nil,
        items: %{run.items | pending: nil}
    }

    brew = Potions.fetch!("BGGamblersBrew")

    items = RunItems.equip(run.items, Relics.fetch!("BGGambling Chip"))

    state =
      PotionInventory.put(
        %{items.state | rng: RNG.new(1), potion_deck: List.delete(items.state.potion_deck, brew)},
        items.owner,
        PotionInventory.for_ascension([brew], 0)
      )

    items = RunItems.roll_event_die(%{items | state: state})

    run = %{run | items: items}
    lock = {:item, :lock_event_die}
    assert items.state.die.face not in [5, 6]

    strategy =
      {:greedy,
       fn frame ->
         if lock in frame.actions do
           # Prefer 6, then 5, then 6 again if the engine's menu stays open.
           %{
             policy:
               Enum.map(frame.actions, fn
                 {:item, {:die_control, _, 6}} -> 3
                 {:item, {:die_control, _, 5}} -> 2
                 _ -> 1
               end)
           }
         else
           %{policy: List.duplicate(1, length(frame.actions))}
         end
       end}

    result = Runner.play(run, rng, strategy, &fixture_guide/1, search(), 400)
    assert result.status == :won

    assert [%{selected: selected, frame: %{actions: actions}}] =
             Enum.filter(result.strategic, &(lock in &1.frame.actions))

    assert lock in actions
    assert {:item, {:die_control, _, 6}} = Enum.at(actions, selected)
    assert Enum.any?(actions, &match?({:item, {:die_control, _, nil}}, &1))
    assert Enum.any?(actions, &match?({:item, {:die_control, _, 5}}, &1))
  end

  test "runs the real campaign through Neow, drafting, combat, and all three bosses" do
    {run, rng} = fast_campaign()
    assert Runner.frame(run).observation.phase == :opening_start
    result = Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), 400)

    assert result == Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), 400)
    assert result.status == :won
    assert result.won
    assert result.floors == 6
    assert result.boss_clears == %{exordium: true, city: true, beyond: true}
    assert result.value == [1.0, 1.0]
    assert length(result.combats) == 6
    assert Enum.any?(result.combats, &(&1.deck_size > length(run.items.deck)))
    assert hd(result.strategic).frame.observation.phase == :opening_start
    assert Enum.all?(result.combats, &(&1.outcome.won and &1.decisions != []))
    assert %{floors: 0, boss_clears: 0, value: [1.0, 1.0]} = hd(result.strategic)

    act_openers = Enum.uniq_by(result.strategic, & &1.frame.observation.region)
    assert [first, second, third] = Enum.map(act_openers, &hd(&1.value))
    assert first > second and second > third

    for decision <- result.strategic do
      assert decision.value == [
               (6 - decision.floors + 2 * (3 - decision.boss_clears)) / 12,
               1.0
             ]
    end

    assert [%{done: true, step_win: 1.0} | previous] = Enum.reverse(result.strategic)
    assert Enum.all?(previous, &match?(%{done: false, step_win: +0.0}, &1))

    for suffix <- Enum.chunk_every(result.strategic, 2, 1) do
      case suffix do
        [current, next] ->
          assert_in_delta current.step_progress, hd(current.value) - hd(next.value), 1.0e-9

        [terminal] ->
          assert terminal.step_progress == hd(terminal.value)
      end
    end

    uncollected =
      Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), 400, collect: false)

    assert uncollected.strategic == []
    assert uncollected.decision_mix.card_claims > 0
    assert uncollected.decision_mix.gold_claims > 0

    assert result.strategic |> Enum.map(& &1.frame.observation.region) |> Enum.uniq() ==
             [:exordium, :city, :beyond]

    for %{frame: frame} <- result.strategic do
      assert length(Model.prepare(frame).actions) == length(frame.actions)
      refute Enum.any?(frame.actions, &match?({:claim_reward, :gold}, &1))
      refute Enum.any?(frame.actions, &match?({:reveal_reward, _}, &1))
    end

    assert Enum.all?(result.combats, fn combat ->
             Enum.all?(combat.decisions, fn row ->
               length(row.policy) == length(row.frame.actions) and Enum.sum(row.policy) == 1.0
             end)
           end)
  end

  test "a decision followed by death on the final attempted floor has zero remaining progress" do
    {run, rng} = campaign("BGInjury")
    result = Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), 400)

    assert result.status == :lost
    assert [%{floor: 1, outcome: %{won: false}}] = result.combats
    assert result.floors == 0
    assert result.analytics.killed_by == hd(run.encounter_decks.exordium.first)

    assert %{
             floors: 0,
             boss_clears: 0,
             value: [+0.0, +0.0],
             done: true,
             step_progress: +0.0,
             step_win: +0.0
           } = List.last(result.strategic)
  end

  test "analytics attributes a loss to the randomly selected event encounter" do
    {run, rng} = campaign("BGInjury")
    keys = ["BoardGame:TheGuardian", "BoardGame:Hexaghost", "BoardGame:SlimeBoss"]
    option = RunEventDefinition.option("fight_boss", [], encounter: keys)

    run = %{
      run
      | phase: :event_combat,
        position: "start",
        floor: 1,
        opening: nil,
        event_encounter: option
    }

    run = put_in(run.items.pending, nil)

    {draw, _} = RNG.random(run.rng)
    result = Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), 400)
    assert result.status == :lost
    assert result.analytics.killed_by == Enum.at(keys, trunc(draw * length(keys)))
  end

  test "analytics attributes a non-combat loss to the event that caused it" do
    run = reward_menu()
    lose_hp = RunEventDefinition.rule(:lose_hp, 99)
    option = RunEventDefinition.option("pay_hp", [lose_hp])
    definition = RunEventDefinition.new("lethal_event", [option])
    {event, rng} = RunEvent.reveal(definition, run.items, run.rng)
    run = %{run | event: event, rng: rng, phase: :event}
    action = {:event, "pay_hp"}
    next = Run.step(run, action)

    assert %{phase: :lost, event: nil, combat: nil, active_encounter: nil} = next
    assert Analytics.record(Analytics.start(run), run, action, next).killed_by == definition.key
  end

  test "retains completed combats at a run limit without labeling an unfinished run a loss" do
    {run, rng} = fast_campaign()
    limit = 30
    result = Runner.play(run, rng, :heuristic, &fixture_guide/1, search(), limit)

    assert result.status == :decision_limit
    assert result.analytics.killed_by == nil
    assert result.strategic == []
    assert result.combats != []
    assert result.floors > 0
    assert hd(result.value) > 0.0
  end

  test "run progress is monotone across floor and boss credits and victory requires all acts" do
    assert Runner.value(0, 0, false, 30) == [0.0, 0.0]
    assert [early, +0.0] = Runner.value(1, 0, false, 30)
    assert [after_boss, +0.0] = Runner.value(1, 1, false, 30)
    assert [next_act, +0.0] = Runner.value(2, 1, false, 30)
    assert 0.0 < early and early < after_boss and after_boss < next_act and next_act < 1.0
    assert [1.0, 1.0] = Runner.value(29, 3, true, 30)
  end

  defp fixture_guide(frame) do
    policy = Enum.map(frame.previews, &if(&1.outcome == :won, do: 1.0, else: 0.0))
    total = Enum.sum(policy)

    probabilities =
      if total > 0,
        do: Enum.map(policy, &(&1 / total)),
        else: List.duplicate(1 / length(policy), length(policy))

    %{policy: probabilities, value: [0.5, 0.5]}
  end

  defp search,
    do: Keyword.put(@search, :potion_pool, Spire.Content.BoardGame.Potions.shuffled_deck(0))

  defp run_analytics(run, limit, score) do
    strategy =
      {:greedy,
       fn frame ->
         %{policy: Enum.map(frame.actions, &score.(frame.observation, &1))}
       end}

    Runner.play(run, RNG.new(0), strategy, &fixture_guide/1, search(), limit)
  end

  defp reward_menu do
    {run, _rng} = campaign("BGStrike_R")
    %{run | phase: :travel, position: "start", opening: nil, items: %{run.items | pending: nil}}
  end

  defp fast_campaign do
    {run, rng} = campaign("BGStrike_R")

    hit =
      Program.hits(Target.relative(:self), EnemySelection.all(), [Quantity.literal(:damage, 99)])

    card = Card.new("test_area_attack", Quantity.literal(:energy, 0), :attack, hit)
    catalog = Catalog.new([card], Map.new(run.items.deck, &{&1, card.key}))
    {put_in(run.items.catalog, catalog), rng}
  end

  defp campaign(card) do
    act = %{
      "start" => "start",
      "rooms" => [["start", 0, "combat"], ["boss", 1, "boss"]],
      "paths" => [["start", "boss"]]
    }

    Scenario.build(
      %{
        "mode" => "run",
        "cards" => [card],
        "copies" => 8,
        "acts" => Map.new(@acts, &{&1, act})
      },
      42
    )
  end
end
