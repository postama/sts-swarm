defmodule Spire.ModelObservationRunTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Effect,
    ModelObservation,
    PotionInventory,
    Power,
    Quantity,
    Relic,
    Run,
    RunEvent,
    RunEventDefinition,
    RunItemHook,
    RunItems,
    RunMap,
    RunRewards,
    State,
    Target
  }

  alias Spire.Content.BoardGame.{Cards, Encounters, Potions, Relics}
  alias Spire.RunMap.Room

  test "combat item handoff joins simultaneous reactions by mechanics after renaming" do
    build = fn first_key, second_key ->
      run = build_run("stable")
      relic = Relics.fetch!("BGTheCourier")
      items = RunItems.equip(run.items, relic)
      enemies = %{"enemy" => Actor.new(:enemy, 10, 10)}

      combat =
        RunItems.begin_combat(items, enemies, ["enemy"], %{"enemy" => Spire.Program.sequence([])})

      {combat, _} = Spire.Combat.start(combat)

      {combat, _} =
        Spire.Combat.step(combat, {:use_relic, Spire.PowerChange.item_key(:relic, relic.key)})

      run = Run.step(%{run | items: items, combat: combat, phase: :combat}, :open_combat_item)

      state =
        Enum.reduce([{first_key, 1}, {second_key, 2}], run.combat.state, fn {key, block}, state ->
          body = Effect.gain_block("player", Quantity.literal(:block, block))
          trigger = Spire.Trigger.new(:attack_played, body, actor: "player")
          Spire.Reactions.register(state, key, trigger)
        end)
        |> Spire.Reactions.record(
          Spire.Event.new(:attack_played, "player", Quantity.literal(:count, 1))
        )

      put_in(run.combat.state, state)
    end

    first = build.("a", "z")
    renamed = build.("z", "a")
    model = ModelObservation.observe(first)
    assert model == ModelObservation.observe(renamed)

    assert model.legal_actions.items ==
             MapSet.new([{:combat_item, {:reaction, 0}}, {:combat_item, {:reaction, 1}}])

    for reference <- model.legal_actions.items do
      assert ModelObservation.engine_action(first, reference) in Run.legal_actions(first)
      assert ModelObservation.engine_action(renamed, reference) in Run.legal_actions(renamed)

      assert ModelObservation.engine_action(first, reference) !=
               ModelObservation.engine_action(renamed, reference)

      assert State.actor!(model_step(first, reference).combat.state, "player").block ==
               State.actor!(model_step(renamed, reference).combat.state, "player").block
    end
  end

  test "Event and Neow choices join to mechanics and translate back after renaming" do
    {original, event_key, option_keys, relic_key, stage_keys} = event_run("original")
    {renamed, _, _, renamed_relic_key, _} = event_run("renamed")
    [equip, trade] = option_keys

    model = ModelObservation.observe(original)
    assert model == ModelObservation.observe(renamed)
    assert_key_free(model, [event_key, relic_key | option_keys ++ stage_keys])

    raw = Run.observe(original)
    assert raw.event.key == event_key
    assert raw.event.revealed_relic == relic_key
    assert Enum.map(raw.event.options, & &1.key) == option_keys
    assert hd(hd(raw.event.options).effects).relic == relic_key

    assert %{ordering: :unordered, items: %{0 => first, 1 => second}} = model.event.options

    assert %{ordering: :ordered, items: [%{op: :equip, relic: relic}, %{op: :gain_gold}]} =
             first.effects

    assert relic == model.event.revealed_relic
    assert relic == hd(model.items.relics.items).definition
    assert %{ordering: :ordered, items: [%{op: :trade_relic}]} = second.effects
    assert first.next_stage != first.stage
    assert %{ordering: :ordered, items: ["deck-copy"]} = model.event.revealed_cards
    assert %{ordering: :unordered, items: bottled} = model.items.bottled
    assert bottled == MapSet.new(["deck-copy"])

    assert {:event, 0} in model.legal_actions.items
    assert {:event, 1, {:relic, 0}} in model.legal_actions.items
    assert {:activate_relic, 0} in model.legal_actions.items
    assert ModelObservation.engine_action(original, {:event, 0}) == {:event, equip}

    action = {:event, 1, {:relic, 0}}

    assert ModelObservation.engine_action(original, action) ==
             {:event, trade, {:relic, relic_key}}

    assert model_step(original, action).items.order == ["BGWingedGreaves"]
    assert model_step(original, {:activate_relic, 0}).items.state.actors["player"].gold == 21
    assert_round_trips(original)
    assert_round_trips(renamed)

    # A map-backed bottled association preserves the source mechanics and copy join.
    mapped = put_in(original.items.bottled, %{relic_key => "deck-copy"})
    mapped_renamed = put_in(renamed.items.bottled, %{renamed_relic_key => "deck-copy"})
    mapped_model = ModelObservation.observe(mapped)
    assert mapped_model == ModelObservation.observe(mapped_renamed)
    assert_key_free(mapped_model, [relic_key, renamed_relic_key])

    assert mapped_model.items.bottled == %{
             ordering: :unordered,
             multiplicities: %{%{copy: "deck-copy", relic: relic} => 1}
           }

    opening = fn run -> %{run | opening: run.event, event: nil, phase: :opening_choice} end
    original = opening.(original)
    renamed = opening.(renamed)
    model = ModelObservation.observe(original)
    assert model == ModelObservation.observe(renamed)
    assert_key_free(model, [event_key, relic_key | option_keys ++ stage_keys])
    assert {:neow, 0} in model.legal_actions.items
    assert ModelObservation.engine_action(original, {:neow, 0}) == {:neow, equip}
    assert_round_trips(original)
    assert_round_trips(renamed)
  end

  test "boss preview keeps lineup order, mechanics and reward while dropping its key" do
    key = "BoardGame:Awakened One"
    run = build_run("original", key)
    raw = Run.observe(run).boss
    model = ModelObservation.observe(run)

    assert raw == Encounters.observe_boss(key, run.ascension)
    assert_key_free(model, [key, "BGAwakenedOne", "BGCultist"])
    assert %{ordering: :ordered, items: members} = model.boss.members
    assert Enum.map(members, & &1.boss) == [false, false, true]
    assert model.boss.reward == raw.reward
    assert model == ModelObservation.observe(build_run("renamed", key))

    assert ModelObservation.observe(build_run("original", "BoardGame:Time Eater")).boss !=
             model.boss

    assert_round_trips(run)
  end

  test "mechanically identical encounters give equal previews under different catalog keys" do
    # Use the two catalog aliases for the same lineup in the explicit preview deck.
    keys = ["BoardGame:Looter (Hard)", "BoardGame:Another Looter (Hard)"]
    [first, second] = Enum.map(keys, &build_run("original", &1))
    assert Run.observe(first).boss.key != Run.observe(second).boss.key
    model = ModelObservation.observe(first)
    assert model == ModelObservation.observe(second)
    assert_key_free(model, keys)
  end

  test "map traversal encodes the relic source and preserves the room join" do
    {run, _, _, _, _} = event_run("original")
    run = %{run | event: nil, phase: :travel, position: "event-room"}
    model = ModelObservation.observe(run)

    action = {:ignore_path, 1, "shop-room"}
    assert action in model.legal_actions.items

    assert ModelObservation.engine_action(run, action) ==
             {:ignore_path, "BGWingedGreaves", "shop-room"}

    assert_key_free(model, ["BGWingedGreaves"])
    assert model_step(run, action).phase == :room
    assert_round_trips(run)
  end

  test "shop, potion inventory and rewards retain indexed choices and duplicate offers" do
    shop = fn prefix ->
      run = build_run(prefix)
      {merchant, items} = Spire.Merchant.open(run.items)
      %{run | shop: merchant, items: items, phase: :room, position: "shop-room"}
    end

    original = shop.("original")
    renamed = shop.("renamed")
    model = ModelObservation.observe(original)
    assert model == ModelObservation.observe(renamed)
    assert_key_free(model, entity_keys(original) ++ entity_keys(renamed))
    assert %{ordering: :ordered, items: [_, _, _, _]} = model.shop.stock
    assert %{ordering: :ordered, items: [_, _]} = model.items.state.potions["player"].items
    assert {:shop, {:buy_shop_item, 0}} in model.legal_actions.items
    assert model_step(original, {:shop, {:buy_shop_item, 0}}).items.deck |> length() == 2
    assert_round_trips(original)
    assert_round_trips(renamed)

    rewards = fn prefix ->
      run = build_run(prefix)
      potion = hd(run.items.state.potion_deck)
      rewards = %{RunRewards.new(gold: 2, normal: 3) | bonus_potions: [potion, potion]}
      %{run | rewards: rewards, phase: :room, position: "shop-room"}
    end

    original = rewards.("original")
    renamed = rewards.("renamed")
    model = ModelObservation.observe(original)
    assert model == ModelObservation.observe(renamed)
    assert_key_free(model, entity_keys(original) ++ entity_keys(renamed))

    assert model.rewards.unrevealed == %{
             ordering: :unordered,
             items: MapSet.new([:gold, :normal])
           }

    assert %{ordering: :ordered, items: [potion, potion]} = model.rewards.bonus_potions
    assert {:claim_bonus_potion, 1} in model.legal_actions.items
    assert_round_trips(original)
    assert_round_trips(renamed)

    reveal = &model_step(&1, {:reveal_reward, :normal})
    original = reveal.(original)
    renamed = reveal.(renamed)
    model = ModelObservation.observe(original)
    assert model == ModelObservation.observe(renamed)
    assert_key_free(model, entity_keys(original) ++ entity_keys(renamed))
    assert %{ordering: :ordered, items: [_, _]} = model.rewards.revealed.normal.cards
    assert {:claim_reward, :normal, {:claim_run_reward, 1}} in model.legal_actions.items
    assert_round_trips(original)
  end

  test "a revealed upgrade reward translates sorted model copies back to deck order" do
    run = build_run("starter")
    card = Catalog.card!(run.items.catalog, "deck-copy")
    items = RunItems.obtain_card(run.items, card)
    run = %{run | items: items, rewards: RunRewards.new(upgrade: 2), phase: :room}
    reference = {:claim_reward, :upgrade, {:choose_run_cards, Enum.sort(items.deck)}}

    assert ModelObservation.engine_action(run, reference) == reference

    run = Run.step(run, {:reveal_reward, :upgrade})
    assert run.items.pending == nil
    assert items.deck != Enum.sort(items.deck)
    assert reference in ModelObservation.observe(run).legal_actions.items

    assert ModelObservation.engine_action(run, reference) ==
             {:claim_reward, :upgrade, {:choose_run_cards, items.deck}}

    next = model_step(run, reference)

    assert Enum.all?(next.items.deck, fn copy ->
             Catalog.card!(next.items.catalog, next.items.state, copy) == card.upgrade
           end)
  end

  test "run item die actions use the same slots as the projected state" do
    run = build_run("original")
    potion = Potions.GamblersBrew.definition()
    state = PotionInventory.put(run.items.state, "player", PotionInventory.new([potion]))
    run = %{run | items: RunItems.roll_event_die(%{run.items | state: state})}

    model = ModelObservation.observe(run)
    assert %{ordering: :unordered, items: %{0 => _}} = model.items.state.die_controls
    assert {:item, {:die_control, 0, 1}} in model.legal_actions.items
    assert {:die_control, 0, 1} in model.items.legal_actions.items
    assert_key_free(model, [potion.key, "@potion-die/0"])
    assert_round_trips(run)
  end

  test "physical deck permutations preserve multi-card offers and model action references" do
    run = build_run("starter")
    card = Catalog.card!(run.items.catalog, "deck-copy")
    items = RunItems.obtain_card(%{run.items | bottled: []}, card)
    effect = Spire.RunItemEffect.new(:remove_cards, Quantity.literal(:count, 2), minimum: 2)

    build = fn deck ->
      %{run | items: RunItems.resolve_effects(%{items | deck: deck}, [effect])}
    end

    first = build.(items.deck)
    second = build.(Enum.reverse(items.deck))
    model = ModelObservation.observe(first)
    assert model == ModelObservation.observe(second)
    [action] = MapSet.to_list(model.items.legal_actions.items)
    assert action == {:choose_run_cards, Enum.sort(items.deck)}
    assert_round_trips(first)
    assert_round_trips(second)
  end

  test "an unowned custom equip rule projects its mechanics and survives worker exchange" do
    build = fn key ->
      run = build_run("stable")
      relic = Relic.new(key, Power.new(key, [], blocked_gains: [:potions]))
      rule = RunEventDefinition.rule(:equip, 1, relic: relic)
      definition = RunEventDefinition.new("event", [RunEventDefinition.option("equip", [rule])])
      {event, rng} = RunEvent.reveal(definition, run.items, run.rng)
      %{run | event: event, rng: rng, phase: :event}
    end

    first = build.("custom")
    renamed = build.("renamed")
    assert ModelObservation.observe(first) == ModelObservation.observe(renamed)

    assert %{effects: %{items: [%{relic: %{abilities: %{blocked_gains: %{items: gains}}}}]}} =
             ModelObservation.observe(first).event.options.items[0]

    assert gains == MapSet.new([:potions])

    first = Spire.Codec.decode_run(Spire.Codec.encode_run(first))
    assert Run.step(first, {:event, "equip"}).items.order == ["custom"]
  end

  test "run action previews do not reveal hidden Event, Merchant, or reward supplies" do
    run = build_run("stable")
    normal = run.items.decks.normal
    alternate = Enum.map(normal, fn _ -> Cards.fetch!("BGFlex") end)

    first =
      run
      |> put_in([Access.key(:event_decks), :exordium], ["BGThe Cleric"])
      |> Run.step({:enter_room, "event-room"})

    second = put_in(first.items.decks.normal, alternate)

    compare = fn first, second, action ->
      assert ModelObservation.observe(first) == ModelObservation.observe(second)
      assert Run.preview(first, action) == Run.preview(second, action)
      assert Spire.Consequence.preview(first, action) == Spire.Consequence.preview(second, action)
    end

    compare.(first, second, {:event, "heal"})

    {shop, items} = Spire.Merchant.open(run.items)
    shop_run = %{run | items: items, shop: shop, phase: :room, position: "shop-room"}
    shop_run = put_in(shop_run.items.decks.normal, normal)
    shop_relic = shop.stock |> Enum.find_index(&(&1.source == :relic))

    compare.(
      shop_run,
      put_in(shop_run.items.decks.normal, alternate),
      {:shop, {:buy_shop_item, shop_relic}}
    )

    rewards = RunRewards.new(normal: 1)
    reward_run = %{run | rewards: rewards, phase: :room, position: "shop-room"}
    reward_run = Run.step(reward_run, {:reveal_reward, :normal})
    first = put_in(reward_run.items.decks.normal, normal)
    second = put_in(reward_run.items.decks.normal, alternate)
    compare.(first, second, {:claim_reward, :normal, {:claim_run_reward, 0}})
  end

  defp event_run(prefix) do
    relic_key = prefix <> "-owned-relic"
    event_key = prefix <> "-event"
    equip = prefix <> "-equip"
    trade = prefix <> "-trade"
    stage = prefix <> "-stage"
    next_stage = prefix <> "-next-stage"

    relic =
      Relic.new(relic_key, Power.new(relic_key, []),
        payment: true,
        price: Quantity.literal(:gold, 3),
        run_hooks: [
          RunItemHook.new(:manual, [
            Effect.gain_gold(Target.relative(:self), Quantity.literal(:gold, 1))
          ])
        ]
      )

    run = build_run(prefix)
    items = run.items |> RunItems.equip(relic) |> RunItems.equip(Relics.fetch!("BGWingedGreaves"))

    definition =
      RunEventDefinition.new(event_key, [
        RunEventDefinition.option(
          equip,
          [
            RunEventDefinition.rule(:equip, 1, relic: relic_key),
            RunEventDefinition.rule(:gain_gold, 2)
          ],
          stage: stage,
          next_stage: next_stage
        ),
        RunEventDefinition.option(trade, [RunEventDefinition.rule(:trade_relic, 1)], stage: stage)
      ])

    event = %RunEvent{
      definition: definition,
      stage: stage,
      revealed_relic: relic_key,
      revealed_cards: ["deck-copy"]
    }

    {%{run | items: items, event: event, phase: :event, position: "event-room"}, event_key,
     [equip, trade], relic_key, [stage, next_stage]}
  end

  defp build_run(prefix, boss \\ "BoardGame:Awakened One") do
    card = %{Cards.fetch!("BGAnger") | key: prefix <> "-card"}
    potion = %{hd(Potions.shuffled_deck(9)) | key: prefix <> "-potion"}
    relic = %{Relics.fetch!("BGRegal Pillow") | key: prefix <> "-shop-relic"}

    state =
      State.new(%{"player" => Actor.new(:player, 6, 12, gold: 20)})
      |> PotionInventory.put("player", PotionInventory.new([potion, potion]))
      |> PotionInventory.put_deck([potion])

    items =
      RunItems.new(
        state,
        "player",
        Catalog.new([card], %{"deck-copy" => card.key}),
        ["deck-copy"],
        bottled: ["deck-copy"],
        decks: %{normal: [card, card], relic: [relic]}
      )

    map =
      RunMap.new(
        [
          %Room{key: "event-room", kind: :event, row: 0},
          %Room{key: "rest-room", kind: :campfire, row: 1},
          %Room{key: "shop-room", kind: :shop, row: 1},
          %Room{key: "boss-room", kind: :boss, row: 2}
        ],
        [{"event-room", "rest-room"}, {"rest-room", "boss-room"}, {"shop-room", "boss-room"}],
        "event-room"
      )

    Run.new(items, %{exordium: map}, encounter_decks: %{exordium: %{boss: [boss]}})
  end

  defp entity_keys(run) do
    [Catalog.card!(run.items.catalog, "deck-copy").key] ++
      Enum.map(run.items.decks.relic ++ run.items.state.potions["player"].items, & &1.key)
  end

  defp model_step(run, ref), do: Run.step(run, ModelObservation.engine_action(run, ref))

  defp assert_round_trips(run) do
    model = ModelObservation.observe(run)
    decoded = Enum.map(model.legal_actions.items, &ModelObservation.engine_action(run, &1))
    assert Enum.sort(decoded) == Enum.sort(Enum.uniq(Run.legal_actions(run)))
  end

  defp assert_key_free(model, keys) do
    strings = binaries(model)
    for key <- keys, do: refute(key in strings)
  end

  defp binaries(value) when is_binary(value), do: [value]
  defp binaries(%MapSet{} = set), do: Enum.flat_map(set, &binaries/1)
  defp binaries(value) when is_map(value), do: Enum.flat_map(value, &binaries/1)
  defp binaries(value) when is_tuple(value), do: value |> Tuple.to_list() |> binaries()
  defp binaries(value) when is_list(value), do: Enum.flat_map(value, &binaries/1)
  defp binaries(_value), do: []
end
