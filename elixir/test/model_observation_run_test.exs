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
