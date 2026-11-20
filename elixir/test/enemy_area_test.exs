defmodule Spire.EnemyAreaTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Condition,
    Effect,
    EnemyEffect,
    EnemyLayout,
    EnemySelection,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/enemy_area.json") |> File.read!() |> :json.decode()

  defp state do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: 3),
      "a" => Actor.new(:enemy, 5, 5),
      "b" => Actor.new(:enemy, 5, 5),
      "c" => Actor.new(:enemy, 5, 5),
      "boss" => Actor.new(:enemy, 20, 20)
    })
    |> EnemyLayout.put_row("c", 1)
    |> EnemyLayout.put_row("boss", 2)
    |> EnemyLayout.put_boss("boss")
    |> State.put_zones("p", Zones.new(hand: ["copy"]))
  end

  test "576 Python plays compare row/all-enemy status application and two-hit groups" do
    assert length(@fixtures["cases"]) == 576

    for example <- @fixtures["cases"] do
      selection =
        if example["scope"] == "enemy_row",
          do: EnemySelection.row("e0"),
          else: EnemySelection.all()

      kind = if example["kind"] == "skill", do: :skill, else: :attack

      body =
        if kind == :skill do
          EnemyEffect.new(selection, :apply_vulnerable, Quantity.literal(:vulnerable, 1))
        else
          Program.hits("p", selection, [
            Quantity.literal(:damage, 2),
            Quantity.literal(:damage, 2)
          ])
        end

      card = Card.new("area", Quantity.literal(:energy, 1), kind, body)
      catalog = Catalog.new([card], %{"area" => "area"})

      enemies =
        for i <- 0..3, into: %{} do
          dead = example["dead"] == i

          {"e#{i}",
           Actor.new(:enemy, if(dead, do: 0, else: 20), 20,
             block: if(dead, do: 0, else: 1),
             vulnerable: if(dead, do: 0, else: example["vulnerable"])
           )}
        end

      actors =
        Map.put(
          enemies,
          "p",
          Actor.new(:player, 10, 10,
            energy: 3,
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      initial =
        State.new(actors, example["seed"])
        |> State.put_zones("p", Zones.new(hand: ["area"]))

      initial =
        Enum.reduce(
          0..3,
          initial,
          &EnemyLayout.put_row(&2, "e#{&1}", Enum.at(example["rows"], &1))
        )

      initial =
        if is_integer(example["boss"]),
          do: EnemyLayout.put_boss(initial, "e#{example["boss"]}"),
          else: initial

      assert CardPlay.legal_actions(initial, catalog, "p") == [Action.play_card("area")]
      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("area"))

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("area")) == %{
               observation: State.observe(done),
               trace: trace
             }

      for i <- 0..3 do
        enemy = State.actor!(done, "e#{i}")
        expected = Enum.at(example["after"]["enemies"], i)

        assert {enemy.hp, enemy.block, enemy.vulnerable} ==
                 {expected["hp"], expected["block"], expected["vulnerable"]}
      end

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "one area resource effect exposes simultaneous reactions after all members change" do
    initial =
      state()
      |> Reactions.register(
        "each-debuff",
        Trigger.new(
          :debuff_applied,
          Effect.gain_block("p", Quantity.literal(:block, 1))
        )
      )
      |> Reactions.register(
        "after-all",
        Trigger.new(
          :debuff_applied,
          Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          actor: "a",
          condition:
            Condition.compare(
              :eq,
              Quantity.resource("boss", :vulnerable),
              Quantity.literal(:vulnerable, 1)
            )
        )
      )

    rule =
      EnemyEffect.new(
        EnemySelection.row("a"),
        :apply_vulnerable,
        Quantity.literal(:vulnerable, 1)
      )

    {queued, trace} = Program.run(initial, rule)
    assert Enum.map(trace, & &1.target) == ["a", "b", "boss"]
    assert Enum.map(["a", "b", "boss", "c"], &State.actor!(queued, &1).vulnerable) == [1, 1, 1, 0]
    assert State.actor!(queued, "p").block == 0
    assert length(Reactions.available(queued)) == 4
    assert length(Enum.uniq(Enum.map(queued.reactions.pending, & &1.batch))) == 1
    assert Program.preview(initial, rule) == %{observation: State.observe(queued), trace: trace}
    last = List.last(Reactions.available(queued))
    {first, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), last)
    assert length(first.reactions.pending) == 3
  end

  test "amount and target set are captured at entry and terminal victory stops later printed effects" do
    initial =
      state()
      |> State.put_actor("a", Actor.new(:enemy, 2, 5))
      |> State.put_actor("b", Actor.new(:enemy, 2, 5))
      |> State.put_actor("boss", Actor.new(:enemy, 2, 20))
      |> State.put_actor("c", Actor.new(:enemy, 0, 5))

    area =
      EnemyEffect.new(
        EnemySelection.all(),
        :damage,
        Quantity.as(:damage, Quantity.shared(:living_enemy_count))
      )

    body = Program.sequence([area, Effect.gain_energy("p", Quantity.literal(:energy, 1))])
    {done, trace} = Program.run(initial, body, combat: true)
    assert Enum.map(trace, & &1.amount) == [3, 3, 3]
    assert State.outcome(done) == :won
    assert State.actor!(done, "p").energy == 3

    assert Program.preview(initial, body, combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert EnemySelection.resolve(done, EnemySelection.all()) == []

    {same, empty} =
      Program.run(
        done,
        EnemyEffect.new(EnemySelection.all(), :apply_weak, Quantity.literal(:weak, 1))
      )

    assert same == done
    assert empty == []
  end

  test "area hit reactions share a window across targets and preserve the order of successive hits" do
    initial =
      state()
      |> Reactions.register(
        "hp",
        Trigger.new(
          :hp_lost,
          Effect.gain_block("p", Quantity.literal(:block, 1))
        )
      )

    rule =
      Program.hits(
        "p",
        EnemySelection.row("a"),
        [Quantity.literal(:damage, 1)],
        Quantity.literal(:count, 2)
      )

    {queued, _} = Program.run(initial, rule)
    assert length(queued.reactions.pending) == 6
    assert length(Reactions.available(queued)) == 3
    assert length(Enum.uniq(Enum.map(queued.reactions.pending, & &1.batch))) == 2
    [first, middle, last] = Reactions.available(queued)
    {queued, _} = Reactions.resolve(queued, last)
    assert Reactions.available(queued) == [first, middle]
    {queued, _} = Reactions.resolve(queued, first)
    {queued, _} = Reactions.resolve(queued, middle)
    assert length(Reactions.available(queued)) == 3
    assert State.actor!(queued, "p").block == 3
  end

  test "selected row hits share modifiers across members, count the Boss once, and consume tokens once per group" do
    initial =
      state()
      |> State.put_stance("p", :wrath)
      |> State.put_actor("p", Actor.new(:player, 10, 10, strength: 8, weak: 2))
      |> State.put_actor("a", Actor.new(:enemy, 40, 40, vulnerable: 2))
      |> State.put_actor("b", Actor.new(:enemy, 40, 40))
      |> State.put_actor("boss", Actor.new(:enemy, 60, 60, vulnerable: 1))

    body =
      Program.hits(
        "p",
        EnemySelection.row("a"),
        [Quantity.literal(:damage, 1)],
        Quantity.literal(:count, 2)
      )

    {done, trace} = Program.run(initial, body)
    hits = Enum.filter(trace, &(&1.op == :hit))

    assert Enum.map(hits, &{&1.target, &1.amount}) == [
             {"a", 10},
             {"b", 9},
             {"boss", 10},
             {"a", 10},
             {"b", 9},
             {"boss", 10}
           ]

    assert State.actor!(done, "p").weak == 1
    assert State.actor!(done, "a").vulnerable == 1
    assert State.actor!(done, "boss").vulnerable == 0
    assert State.actor!(done, "c").hp == 5
    assert Program.preview(initial, body) == %{observation: State.observe(done), trace: trace}
  end

  test "row anchors bind through cards; snapshots and queued event amounts retain their scopes and exchange" do
    selection = EnemySelection.row(Target.relative(:target))

    body =
      Program.snapshot(
        Quantity.literal(:vulnerable, 2),
        EnemyEffect.new(selection, :apply_vulnerable, Quantity.saved(:vulnerable))
      )

    card = Card.new("row-card", Quantity.literal(:energy, 1), :skill, body, target: :enemy)
    catalog = Catalog.new([card], %{"copy" => card.key})
    assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
    assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    {done, trace} = CardPlay.play(state(), catalog, "p", Action.play_card("copy", "c"))
    assert Enum.map(["a", "b", "c", "boss"], &State.actor!(done, &1).vulnerable) == [0, 0, 2, 2]

    assert CardPlay.preview(state(), catalog, "p", Action.play_card("copy", "c")) == %{
             observation: State.observe(done),
             trace: trace
           }

    trigger =
      Trigger.new(
        :hit_dealt,
        EnemyEffect.new(EnemySelection.row("a"), :damage, Quantity.event_amount(:damage)),
        actor: "p"
      )

    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger

    queued =
      Reactions.register(state(), "splash", trigger)
      |> Reactions.record(Spire.Event.new(:hit_dealt, "p", Quantity.literal(:damage, 2)))

    [id] = Reactions.available(queued)
    {resolved, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
    assert Enum.map(["a", "b", "c", "boss"], &State.actor!(resolved, &1).hp) == [3, 3, 5, 18]
  end

  test "strict area grammars reject unknown selection fields, operations and incompatible units" do
    area =
      EnemyEffect.new(
        EnemySelection.row(Target.relative(:target)),
        :apply_vulnerable,
        Quantity.literal(:vulnerable, 1)
      )

    assert Codec.decode_rule(Codec.encode_rule(area)) == area
    hits = Program.hits("p", EnemySelection.all(), [Quantity.literal(:damage, 1)])
    assert Codec.decode_rule(Codec.encode_rule(hits)) == hits
    assert Program.mechanics(area).effect.amount == %{op: :literal, unit: :vulnerable, value: 1}
    encoded = :json.decode(Codec.encode_rule(area))

    for bad <- [
          Map.put(encoded, "schema_version", 15),
          put_in(encoded, ["payload", "selection", "scope"], "run_code"),
          put_in(encoded, ["payload", "selection", "unknown"], true),
          put_in(encoded, ["payload", "effect", "op"], "draw"),
          put_in(encoded, ["payload", "effect", "amount", "unit"], "damage")
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert_raise ArgumentError, fn ->
      apply(EnemyEffect, :new, [EnemySelection.all(), :draw, Quantity.literal(:count, 1)])
    end

    assert_raise ArgumentError, fn -> EnemySelection.row(nil) end
    assert_raise KeyError, fn -> EnemySelection.resolve(state(), EnemySelection.row("p")) end

    assert_raise ArgumentError, fn ->
      Spire.Resolver.resolve_batch(state(), [Effect.roll_die("p")])
    end
  end
end
