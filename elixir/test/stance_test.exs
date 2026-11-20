defmodule Spire.StanceTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Condition,
    Effect,
    Program,
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.Metallicize
  @fixtures __DIR__ |> Path.join("fixtures/stances.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  defp state(hp \\ 10),
    do: State.new(%{"p" => Actor.new(:player, hp, hp), "e" => Actor.new(:enemy, 100, 100)})

  defp combat(state, catalog \\ Catalog.new([], %{})) do
    state =
      if Map.has_key?(state.zones, "p"), do: state, else: State.put_zones(state, "p", Zones.new())

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {ready, _} = Combat.start(combat)
    ready
  end

  test "54 Python transitions verify same-stance exclusion, Calm Energy, caps and exact RNG" do
    assert length(@fixtures["transitions"]) == 54

    for example <- @fixtures["transitions"] do
      initial = state() |> State.put_stance("p", stance(example["before"]))
      initial = %{initial | rng: Spire.RNG.new(example["seed"])}

      initial =
        State.put_actor(initial, "p", %{State.actor!(initial, "p") | energy: example["energy"]})

      rule = StanceChange.new(Target.relative(:self), stance(example["after"]))
      rule = Codec.decode_rule(Codec.encode_rule(rule)) |> Program.bind_targets(%{self: "p"})
      {done, trace} = Program.run(initial, rule)
      assert State.stance!(done, "p") == stance(example["after"])
      assert State.actor!(done, "p").energy == example["after_energy"]
      assert TurnStats.get(done, "p").stance_changes == if(example["changed"], do: 1, else: 0)
      assert done.rng.state == example["rng_state"]
      assert List.last(trace).changed == example["changed"]
      assert Program.preview(initial, rule) == %{observation: State.observe(done), trace: trace}
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "48 Python hit groups verify Wrath adds to each hit separately from capped Strength" do
    assert length(@fixtures["hits"]) == 48

    for example <- @fixtures["hits"] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: example["strength"], weak: example["weak"]),
          "e" =>
            Actor.new(:enemy, 100, 100,
              block: example["block"],
              vulnerable: example["vulnerable"]
            )
        })
        |> State.put_stance("p", stance(example["stance"]))

      rule = Program.hits("p", ["e"], [Quantity.literal(:damage, 1)], Quantity.literal(:count, 3))
      {done, trace} = Program.run(initial, rule, combat: true)
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after_hp"], example["after_block"], example["after_vulnerable"]}

      assert State.actor!(done, "p").weak == example["after_weak"]
      assert State.actor!(done, "p").strength == example["strength"]
      hits = Enum.filter(trace, &(&1.op == :hit))
      assert length(hits) == 3

      assert Enum.all?(
               hits,
               &(&1.stance_bonus == if(example["stance"] == "wrath", do: 1, else: 0))
             )

      assert Program.preview(initial, rule, combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "18 Python round checkpoints verify blockable Wrath damage, lethal defeat and next-turn reset" do
    assert length(@fixtures["turns"]) == 18

    for example <- @fixtures["turns"] do
      ready = combat(state(example["hp"]))
      initial = State.put_stance(ready.state, "p", stance(example["stance"]))

      initial =
        State.put_actor(initial, "p", %{State.actor!(initial, "p") | block: example["block"]})

      {done, trace} = Combat.step(%{ready | state: initial}, :end_turn)
      assert State.actor!(done.state, "p").hp == example["after_hp"]
      assert State.actor!(done.state, "p").block == example["after_block"]
      assert done.phase == if(example["lost"], do: :lost, else: :play)
      assert State.stance!(done.state, "p") == stance(example["stance"])
      refute Enum.any?(trace, &(&1.op == :hit))
      assert Codec.decode_combat(Codec.encode_combat(done)) == done
    end
  end

  test "end abilities grant Block before Wrath damage, which resolves once before hand discard" do
    marker = Card.new("marker", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([marker], %{"marker" => "marker"})
    ready = combat(State.put_zones(state(), "p", Zones.new(hand: ["marker"])), catalog)

    {initial, _} =
      Program.run(
        State.put_stance(ready.state, "p", :wrath),
        Spire.PowerChange.new(
          :apply_power,
          "p",
          Metallicize.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {waiting, _} = Combat.step(%{ready | state: initial}, :end_turn)
    assert waiting.wrath_end_pending
    assert State.actor!(waiting.state, "p").hp == 10
    [id] = Reactions.available(waiting.state)

    {done, trace} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

    damage = Enum.find(trace, &(&1.op == :damage))
    assert {damage.amount, damage.block_consumed, damage.hp_lost} == {1, 1, 0}
    refute done.wrath_end_pending
    assert State.actor!(done.state, "p").hp == 10
    assert Combat.legal_actions(done) == [{:discard, "marker"}]
    {next, trace} = Combat.step(done, {:discard, "marker"})
    refute Enum.any?(trace, &(&1.op == :damage))
    assert State.actor!(next.state, "p").hp == 10
  end

  test "the final stance after end abilities decides the penalty; lethal damage prevents discard" do
    for {from, to, hp} <- [{:wrath, :neutral, 10}, {:calm, :wrath, 9}] do
      ready = combat(state())

      initial =
        ready.state
        |> State.put_stance("p", from)
        |> Reactions.register(
          "end-change",
          Trigger.new(:turn_end, StanceChange.new("p", to), actor: "p")
        )

      {waiting, _} = Combat.step(%{ready | state: initial}, :end_turn)
      [id] = Reactions.available(waiting.state)
      {done, _} = Combat.step(waiting, {:reaction, id})
      assert State.actor!(done.state, "p").hp == hp
      assert State.stance!(done.state, "p") == to
    end

    marker = Card.new("marker", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    ready =
      combat(
        State.put_zones(state(1), "p", Zones.new(hand: ["marker"])),
        Catalog.new([marker], %{"marker" => "marker"})
      )

    {lost, _} =
      Combat.step(%{ready | state: State.put_stance(ready.state, "p", :wrath)}, :end_turn)

    assert lost.phase == :lost
    assert State.zones!(lost.state, "p").hand == ["marker"]
    assert Combat.legal_actions(lost) == []
  end

  test "stance predicates and change facts are shared, and combat setup resets without Calm exit Energy" do
    own = Target.relative(:self)
    condition = Condition.stance_is(own, :wrath)

    rule =
      Program.sequence([
        StanceChange.new(own, :wrath),
        Program.conditional(
          condition,
          Effect.gain_block(own, Quantity.literal(:block, 2))
        )
      ])
      |> Program.bind_targets(%{self: "p"})

    initial =
      Reactions.register(
        state(),
        "change",
        Trigger.new(
          :stance_changed,
          Effect.draw("p", Quantity.literal(:count, 0)),
          actor: "p",
          condition: Condition.stance_is("p", :wrath)
        )
      )

    {done, _} = Program.run(initial, Codec.decode_rule(Codec.encode_rule(rule)))
    assert State.actor!(done, "p").block == 2
    assert length(Reactions.available(done)) == 1
    assert TurnStats.get(done, "p").stance_changes == 1
    assert State.observe(done).stances["p"].hit_bonus == %{op: :literal, unit: :damage, value: 1}
    refute Map.has_key?(State.observe(done), :rng)

    for stance <- [:calm, :wrath] do
      initial = state() |> State.put_stance("p", stance)
      ready = combat(initial)
      assert State.stance!(ready.state, "p") == :neutral
      assert State.actor!(ready.state, "p").energy == 3
      assert TurnStats.get(ready.state, "p").stance_changes == 0
    end
  end

  test "strict exchange rejects missing stances, enemy owners and altered arithmetic" do
    node = :json.decode(Codec.encode_state(state()))

    for bad <- [
          update_in(node, ["payload"], &Map.delete(&1, "stances")),
          put_in(node, ["payload", "stances", "e"], "wrath"),
          put_in(node, ["payload", "stances", "p"], "divinity")
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(:json.encode(bad) |> IO.iodata_to_binary())
      end
    end

    rule = :json.decode(Codec.encode_rule(StanceChange.new("p", :wrath)))
    bad = put_in(rule, ["payload", "stance", "hit_bonus", "value"], 100)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(bad) |> IO.iodata_to_binary())
    end

    assert_raise ArgumentError, fn ->
      StanceChange.resolve(state(), StanceChange.new("e", :wrath))
    end
  end

  test "Wrath changes outgoing hits only; preview includes blockable end damage before discard" do
    initial = State.put_stance(state(), "p", :wrath)
    {raw, _} = Program.run(initial, Effect.damage("e", Quantity.literal(:damage, 1)))
    assert State.actor!(raw, "e").hp == 99
    {incoming, _} = Program.run(initial, Program.hits("e", ["p"], [Quantity.literal(:damage, 2)]))
    assert State.actor!(incoming, "p").hp == 8
    marker = Card.new("marker", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    ready =
      combat(
        State.put_zones(state(), "p", Zones.new(hand: ["marker"])),
        Catalog.new([marker], %{"marker" => "marker"})
      )

    ready = %{ready | state: State.put_stance(ready.state, "p", :wrath)}
    {done, trace} = Combat.step(ready, :end_turn)
    assert Combat.preview(ready, :end_turn) == %{observation: Combat.observe(done), trace: trace}
    assert done.phase == :discard
    assert State.actor!(done.state, "p").hp == 9
    refute done.wrath_end_pending

    bad =
      :json.decode(Codec.encode_combat(ready))
      |> put_in(["payload", "phase"], "discard")
      |> put_in(["payload", "wrath_end_pending"], true)

    assert_raise ArgumentError, fn ->
      Codec.decode_combat(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end
end
