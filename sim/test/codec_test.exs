defmodule Spire.CodecTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Condition, Effect, Program, Quantity, State, Zones}

  defp state do
    State.new(%{"player" => Actor.new(:player, 5, 10, energy: 3)}, -1)
    |> State.put_zones("player", Zones.new(draw: ["a", "b"], discard: ["c"]))
  end

  defp rule do
    amount = Quantity.literal(:block, 1) |> Quantity.scale(2)

    condition =
      Condition.all([
        Condition.compare(:lt, Quantity.resource("player", :hp), Quantity.literal(:hp, 10)),
        Condition.negate(Condition.any([]))
      ])

    Program.sequence([
      Effect.spend_energy("player", Quantity.literal(:energy, 1)),
      Program.conditional(
        condition,
        Program.repeat(Quantity.literal(:count, 2), Effect.gain_block("player", amount))
      ),
      Effect.draw("player", Quantity.literal(:count, 2))
    ])
  end

  test "rules round-trip without dropping nested conditions, repeats or numeric units" do
    encoded = Codec.encode_rule(rule())
    assert Codec.decode_rule(encoded) == rule()
    assert Codec.encode_rule(Codec.decode_rule(encoded)) == encoded
    assert :json.decode(encoded)["schema_version"] == 1
    assert Program.mechanics(Codec.decode_rule(encoded)) == Program.mechanics(rule())
  end

  test "full state round-trips for trusted workers, separately from public observations" do
    encoded = Codec.encode_state(state())
    assert Codec.decode_state(encoded) == state()
    assert Codec.encode_state(Codec.decode_state(encoded)) == encoded
    refute Map.has_key?(State.observe(state()), :rng)
    assert :json.decode(encoded)["payload"]["rng"] == state().rng.state
    expected = Program.run(state(), rule())

    tasks =
      for _ <- 1..4 do
        Task.async(fn ->
          Program.run(Codec.decode_state(encoded), Codec.decode_rule(Codec.encode_rule(rule())))
        end)
      end

    assert Enum.all?(Task.await_many(tasks), &(&1 == expected))
  end

  test "populated combat state retains attachments, guards, history, summons, regrowth and continuations" do
    alias Spire.{
      Action,
      Card,
      CardAttachment,
      CardPlay,
      CardRef,
      Catalog,
      EnemyDefinition,
      EnemyRegrowth,
      HpLossGuard,
      Power,
      PowerChange,
      Reactions,
      Summon,
      Trigger
    }

    one = Quantity.literal(:count, 1)
    zero = Quantity.literal(:energy, 0)
    idle = Program.sequence([])

    attachment =
      CardAttachment.new(
        "p",
        CardRef.relative(:source),
        "e",
        Spire.AttachmentFixture.power(),
        Quantity.literal(:damage, 2)
      )

    guard = HpLossGuard.new("p", CardRef.relative(:source), one)

    cards = [
      Card.new("attached", zero, :skill, attachment),
      Card.new("guard", zero, :power, guard)
    ]

    catalog = Catalog.new(cards, %{"a" => "attached", "g" => "guard"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 10, 10),
        "regrow" => Actor.new(:enemy, 4, 4)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "g"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("a"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("g"))

    regrowth =
      Power.new("regrowth", [], regrowth: EnemyRegrowth.new("group", Quantity.literal(:hp, 2)))

    summon = Summon.new("e", [EnemyDefinition.new("minion", 3, idle)], one)

    body =
      Program.sequence([
        summon,
        PowerChange.new(:apply_power, "regrow", regrowth, one),
        Effect.damage("regrow", Quantity.literal(:damage, 4))
      ])

    {state, _} = Program.run(state, body)

    state =
      Reactions.register(state, "test reaction", Trigger.new(:block_gained, idle, actor: "p"))

    continuation =
      Program.sequence([
        Effect.gain_block("p", Quantity.literal(:block, 1)),
        Program.reaction_checkpoint(),
        Effect.heal("p", Quantity.literal(:hp, 1))
      ])

    {waiting, _} = Program.run(state, continuation, catalog: catalog)

    assert waiting.card_attachments["a"].target == "e"
    assert [%{card: "g", remaining: 1}] = waiting.hp_loss_guards["p"]
    assert length(waiting.card_history) == 2
    assert map_size(waiting.summons) == 1
    assert waiting.regrowing == %{"regrow" => regrowth}
    assert [frame] = waiting.reaction_continuations
    assert frame.catalog == catalog
    encoded = Codec.encode_state(waiting)
    assert Codec.decode_state(encoded) == waiting
    assert Codec.encode_state(Codec.decode_state(encoded)) == encoded
  end

  test "run checkpoints retain populated Event and Merchant decisions" do
    alias Spire.{Catalog, Run, RunItems, RunMap}
    alias Spire.Content.BoardGame.{Cards, Relics}
    alias Spire.RunMap.Room

    card = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([card], %{"a" => card.key})
    state = State.new(%{"p" => Actor.new(:player, 10, 10, gold: 12)})

    items =
      RunItems.new(state, "p", catalog, ["a"],
        decks: %{normal: [Cards.fetch!("BGAnger")], relic: [Relics.fetch!("BGRegal Pillow")]}
      )

    rooms = [%Room{key: "event", row: 0, kind: :event}, %Room{key: "shop", row: 1, kind: :shop}]
    maps = %{exordium: RunMap.new(rooms, [{"event", "shop"}], "event")}
    initial = Run.new(items, maps, event_decks: %{exordium: ["BGThe Cleric"]})
    event = Run.step(initial, {:enter_room, "event"})
    assert event.event.definition.key == "BGThe Cleric"
    assert Codec.decode_run(Codec.encode_run(event)) == event

    shop = event |> Run.step({:event, "heal"}) |> Run.step({:enter_room, "shop"})
    assert shop.shop.stock != []
    assert Codec.decode_run(Codec.encode_run(shop)) == shop
  end

  test "schemas reject unknown operations, fields and unit mismatches without creating atoms" do
    encoded = rule() |> Codec.encode_rule() |> :json.decode()
    bad = put_in(encoded, ["payload", "op"], "execute_arbitrary_code")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    assert_raise ArgumentError, fn -> Codec.decode_rule(Codec.encode_state(state())) end
    bad = Map.put(encoded, "schema_version", 999)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    read = Quantity.resource("player", :block) |> then(&Quantity.as(:damage, &1))
    effect = Effect.damage("player", read) |> Codec.encode_rule() |> :json.decode()
    bad = put_in(effect, ["payload", "amount", "input", "unit"], "hp")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    bad = Map.put(encoded["payload"], "silently_ignored_condition", true)
    bad = Map.put(encoded, "payload", bad)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end
  end

  test "all document kinds share frozen schema one and reject other versions strictly" do
    empty = Program.sequence([])
    card = Spire.Card.new("probe", Quantity.literal(:energy, 0), :skill, empty)
    catalog = Spire.Catalog.new([card], %{"copy" => card.key})

    actor_state =
      State.new(
        %{"player" => Actor.new(:player, 5, 10), "enemy" => Actor.new(:enemy, 10, 10)},
        -1
      )
      |> State.put_zones("player", Zones.new(hand: ["copy"]))

    combat = Spire.Combat.new(actor_state, catalog, "player", ["enemy"], %{"enemy" => empty})
    action = Spire.Action.play_card("copy")

    items = Spire.RunItems.new(actor_state, "player", catalog, ["copy"])
    room = %Spire.RunMap.Room{key: "rest", row: 0, kind: :campfire}
    run = Spire.Run.new(items, %{exordium: Spire.RunMap.new([room], [], "rest")})

    records = [
      {"rule", rule(), &Codec.encode_rule/1, &Codec.decode_rule/1},
      {"trigger", Spire.Trigger.new(:card_played, empty, actor: "player"),
       &Codec.encode_trigger/1, &Codec.decode_trigger/1},
      {"enemy_pattern", Spire.EnemyPattern.fixed(empty), &Codec.encode_enemy_pattern/1,
       &Codec.decode_enemy_pattern/1},
      {"die_control", Spire.DieControl.new(:select), &Codec.encode_die_control/1,
       &Codec.decode_die_control/1},
      {"card", card, &Codec.encode_card/1, &Codec.decode_card/1},
      {"catalog", catalog, &Codec.encode_catalog/1, &Codec.decode_catalog/1},
      {"action", action, &Codec.encode_action/1, &Codec.decode_action/1},
      {"combat", combat, &Codec.encode_combat/1, &Codec.decode_combat/1},
      {"combat_action", {:play, action}, &Codec.encode_combat_action/1,
       &Codec.decode_combat_action/1},
      {"state", actor_state, &Codec.encode_state/1, &Codec.decode_state/1},
      {"potion", Spire.Content.BoardGame.Potions.fetch!("BGFire Potion"), &Codec.encode_potion/1,
       &Codec.decode_potion/1},
      {"relic", Spire.Content.BoardGame.Relics.fetch!("BGAnchor"), &Codec.encode_relic/1,
       &Codec.decode_relic/1},
      {"run_items", items, &Codec.encode_run_items/1, &Codec.decode_run_items/1},
      {"run_item_action", :lock_event_die, &Codec.encode_run_item_action/1,
       &Codec.decode_run_item_action/1},
      {"run", run, &Codec.encode_run/1, &Codec.decode_run/1},
      {"run_action", {:enter_room, "rest"}, &Codec.encode_run_action/1,
       &Codec.decode_run_action/1}
    ]

    assert Codec.schema_version() == 1

    golden =
      Map.new(records, fn {kind, value, encode, _decode} ->
        {kind, :json.decode(encode.(value))}
      end)

    expected = __DIR__ |> Path.join("fixtures/codec_v1.json") |> File.read!() |> :json.decode()
    assert golden == expected

    for {kind, value, encode, decode} <- records do
      encoded = encode.(value)
      doc = :json.decode(encoded)
      assert doc["schema_version"] === 1
      assert doc["kind"] == kind
      assert decode.(encoded) == value
      assert encode.(decode.(encoded)) == encoded

      for version <- [0, -1, 2, 5, 10, 36, 37, 38, 41, 50, 1.0, "1", true, :null] do
        bad = Map.put(doc, "schema_version", version)
        assert_raise ArgumentError, fn -> decode.(:json.encode(bad) |> IO.iodata_to_binary()) end
      end
    end
  end

  test "nested combat and action envelopes use and validate the same frozen schema" do
    empty = Program.sequence([])
    card = Spire.Card.new("probe", Quantity.literal(:energy, 0), :skill, empty)
    catalog = Spire.Catalog.new([card], %{"copy" => card.key})

    actor_state =
      State.new(%{"player" => Actor.new(:player, 5, 10), "enemy" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("player", Zones.new(hand: ["copy"]))

    combat = Spire.Combat.new(actor_state, catalog, "player", ["enemy"], %{"enemy" => empty})
    doc = :json.decode(Codec.encode_combat(combat))

    for nested <- ["state", "catalog"] do
      assert doc["payload"][nested]["schema_version"] === 1
      bad = put_in(doc, ["payload", nested, "schema_version"], 50)

      assert_raise ArgumentError, fn ->
        Codec.decode_combat(:json.encode(bad) |> IO.iodata_to_binary())
      end
    end

    doc = :json.decode(Codec.encode_combat_action({:play, Spire.Action.play_card("copy")}))
    assert doc["payload"]["action"]["schema_version"] === 1
    bad = put_in(doc, ["payload", "action", "schema_version"], 2)

    assert_raise ArgumentError, fn ->
      Codec.decode_combat_action(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end

  test "encode_run_action and decode_run_action round-trip 2-tuple event actions" do
    encoded = Codec.encode_run_action({:event, "accept"})
    assert Codec.decode_run_action(encoded) == {:event, "accept"}
  end
end
