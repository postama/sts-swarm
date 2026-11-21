defmodule Spire.ReactionsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    CardRef,
    Codec,
    Condition,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/reactions.json") |> File.read!() |> :json.decode()

  test "deferred quantity-scaled reactions agree with Python's card-play path" do
    for example <- @fixtures["cases"] do
      limit = if example["limit"] == :null, do: nil, else: example["limit"]

      trigger =
        Trigger.new(
          :damage_hp_lost,
          Effect.gain_block("player", Quantity.as(:block, Quantity.event_amount(:hp))),
          actor: "enemy",
          max_per_turn: limit
        )

      state =
        state()
        |> State.put_actor("player", Actor.new(:player, 5, 10, block: example["initial_block"]))
        |> State.put_actor("enemy", Actor.new(:enemy, 50, 50))
        |> Reactions.register("source", trigger)

      hit = Effect.damage("enemy", Quantity.literal(:damage, example["first_damage"]))
      heal = Effect.heal("enemy", Quantity.literal(:hp, 1))
      second = Effect.damage("enemy", Quantity.literal(:damage, 3))
      {state, _} = Program.run(state, Program.sequence([hit, heal, second]))
      state = drain(state)
      assert State.actor!(state, "enemy").hp == example["enemy_hp"]
      assert State.actor!(state, "player").block == example["block"]
    end
  end

  defp state do
    State.new(%{
      "player" => Actor.new(:player, 5, 10, energy: 1),
      "enemy" => Actor.new(:enemy, 20, 20)
    })
    |> State.put_zones("player", Zones.new(draw: ["a", "b", "c"]))
  end

  defp event(type), do: Event.new(type, "player", Quantity.literal(Event.unit(type), 1))

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {state, _} = Reactions.resolve(state, id)
        drain(state)
    end
  end

  test "effects enqueue bounded quantities and reactions wait until printed program finishes" do
    body = Effect.damage("enemy", Quantity.as(:damage, Quantity.event_amount(:block)))
    trigger = Trigger.new(:block_gained, body, actor: "player")
    state = Reactions.register(state(), "relic:0", trigger)
    gain = Effect.gain_block("player", Quantity.literal(:block, 3))
    clear = Effect.lose_block("player", Quantity.resource("player", :block))
    {next, trace} = Program.run(state, Program.sequence([gain, clear]))
    assert Enum.map(trace, & &1.op) == [:gain_block, :lose_block]
    assert State.actor!(next, "enemy").hp == 20
    assert State.actor!(next, "player").block == 0
    [id] = Reactions.available(next)
    {resolved, reaction_trace} = Reactions.resolve(next, id)
    assert State.actor!(resolved, "enemy").hp == 17
    assert Enum.map(reaction_trace, & &1.op) == [:reaction_resolved, :damage]

    assert Reactions.preview(next, id) == %{
             observation: State.observe(resolved),
             trace: reaction_trace
           }

    assert next == Codec.decode_state(Codec.encode_state(next))
  end

  test "simultaneous reactions are choices and their chosen order can change the result" do
    double =
      Trigger.new(:turn_start, Effect.gain_energy("player", Quantity.resource("player", :energy)))

    spend = Trigger.new(:turn_start, Effect.spend_energy("player", Quantity.literal(:energy, 1)))

    state =
      state()
      |> Reactions.register("double", double)
      |> Reactions.register("spend", spend)
      |> Reactions.record(event(:turn_start))

    [double_id, spend_id] = Reactions.available(state)
    {first, _} = Reactions.resolve(state, double_id)
    {first, _} = Reactions.resolve(first, spend_id)
    {second, _} = Reactions.resolve(state, spend_id)
    {second, _} = Reactions.resolve(second, double_id)
    assert State.actor!(first, "player").energy == 1
    assert State.actor!(second, "player").energy == 0
  end

  test "start-of-combat and start-of-turn abilities can share one explicit window" do
    gain = Effect.gain_energy("player", Quantity.literal(:energy, 1))

    state =
      state()
      |> Reactions.register("a", Trigger.new(:turn_start, gain))
      |> Reactions.register("b", Trigger.new(:combat_start, gain))
      |> Reactions.record_window([event(:turn_start), event(:combat_start)])

    assert length(Reactions.available(state)) == 2
    assert Enum.uniq(Enum.map(state.reactions.pending, & &1.batch)) |> length() == 1
  end

  test "later event batches and newly generated reactions cannot overtake earlier batches" do
    gain = Effect.gain_energy("player", Quantity.literal(:energy, 1))

    state =
      state()
      |> Reactions.register("start", Trigger.new(:turn_start, gain))
      |> Reactions.register(
        "energy",
        Trigger.new(:energy_gained, Effect.gain_block("player", Quantity.literal(:block, 1)))
      )
      |> Reactions.record_all([event(:turn_start), event(:turn_start)])

    [first, second] = state.reactions.pending
    assert_raise ArgumentError, fn -> Reactions.resolve(state, second.id) end
    {next, _} = Reactions.resolve(state, first.id)
    assert Reactions.available(next) == [second.id]
    assert length(next.reactions.pending) == 2
  end

  test "turn limits reserve uses when queued and combat limits survive turn resets" do
    trigger =
      Trigger.new(:turn_start, Effect.gain_energy("player", Quantity.literal(:energy, 1)),
        max_per_turn: 2,
        max_per_combat: 3
      )

    state = Reactions.register(state(), "limited", trigger)

    queued =
      Enum.reduce(1..4, state, fn _, state -> Reactions.record(state, event(:turn_start)) end)

    assert length(queued.reactions.pending) == 2
    assert_raise ArgumentError, fn -> Reactions.reset_turn(queued) end

    next =
      queued
      |> drain()
      |> Reactions.reset_turn()
      |> Reactions.record(event(:turn_start))
      |> Reactions.record(event(:turn_start))

    assert length(next.reactions.pending) == 1
    assert next.reactions.combat_uses["limited"] == 3
    assert State.actor!(state, "player").energy == 1
  end

  test "event predicates snapshot occurrence state; execution predicates recheck later" do
    condition =
      Condition.compare(
        :eq,
        Quantity.resource("player", :hand_count),
        Quantity.literal(:count, 1)
      )

    living = Condition.compare(:gt, Quantity.resource("player", :hp), Quantity.literal(:hp, 0))

    trigger =
      Trigger.new(:card_drawn, Effect.gain_energy("player", Quantity.literal(:energy, 1)),
        condition: condition,
        resolution_condition: living
      )

    state = Reactions.register(state(), "on-first-draw", trigger)
    {drawn, _} = Resolver.resolve(state, Effect.draw("player", Quantity.literal(:count, 3)))
    assert length(drawn.reactions.pending) == 1
    [id] = Reactions.available(drawn)
    {next, _} = Reactions.resolve(drawn, id)
    assert State.actor!(next, "player").energy == 2
    {dead, _} = Resolver.resolve(drawn, Effect.lose_hp("player", Quantity.literal(:hp, 10)))
    {skipped, trace} = Reactions.resolve(dead, id)
    assert [%{op: :reaction_skipped}] = trace
    assert State.actor!(skipped, "player").energy == 1
  end

  test "event amount is actual resource change, with units preserved in definition and snapshot" do
    trigger =
      Trigger.new(
        :block_gained,
        Effect.gain_energy("player", Quantity.as(:energy, Quantity.event_amount(:block)))
      )

    state =
      state()
      |> State.put_actor("player", Actor.new(:player, 5, 10, block: 19))
      |> Reactions.register("gain", trigger)

    {next, _} = Resolver.resolve(state, Effect.gain_block("player", Quantity.literal(:block, 10)))
    [reaction] = next.reactions.pending
    assert reaction.body.amount.expression == {:as, Quantity.literal(:block, 1)}
    assert Trigger.mechanics(trigger).body.amount.input.op == :event_amount
    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger

    assert_raise FunctionClauseError, fn ->
      Trigger.new(:block_gained, Effect.heal("player", Quantity.event_amount(:hp)))
    end
  end

  test "unregistering preserves queued snapshots; unrelated event units do not bind" do
    trigger = Trigger.new(:hp_lost, Effect.heal("player", Quantity.event_amount(:hp)))

    state =
      state() |> Reactions.register("recover", trigger) |> Reactions.record(event(:block_gained))

    assert state.reactions.pending == []
    {next, _} = Resolver.resolve(state, Effect.lose_hp("player", Quantity.literal(:hp, 2)))
    next = Reactions.unregister(next, "recover")
    [id] = Reactions.available(next)
    {healed, _} = Reactions.resolve(next, id)
    assert State.actor!(healed, "player").hp == 5
    assert Codec.decode_state(Codec.encode_state(next)) == next
  end

  test "reaction preview stops before hidden draws without consulting their order or RNG" do
    trigger = Trigger.new(:turn_start, Effect.draw("player", Quantity.literal(:count, 1)))
    state = state() |> Reactions.register("draw", trigger) |> Reactions.record(event(:turn_start))
    other = state |> State.put_zones("player", Zones.new(draw: ["b", "a", "c"]))
    other = %{other | rng: Spire.RNG.new(123)}
    [id] = Reactions.available(state)
    assert Reactions.preview(state, id) == Reactions.preview(other, id)
    assert Reactions.preview(state, id).status == :requires_chance
    assert Codec.decode_state(Codec.encode_state(state)) == state
    document = Codec.encode_state(state) |> :json.decode()
    assert document["schema_version"] == 42
    document = Map.put(document, "schema_version", 1)

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(document)))
    end
  end

  test "copy filters match physical events and reserve limits only for matching copies" do
    gain = Effect.gain_energy("player", Quantity.literal(:energy, 1))
    own = Trigger.new(:card_exhausted, gain, card: "copy-a", actor: "player", max_per_turn: 1)

    state =
      state()
      |> Reactions.register("own", own)
      |> Reactions.register("all", Trigger.new(:card_exhausted, gain))

    count = Quantity.literal(:count, 1)

    state =
      Reactions.record_all(state, [
        Event.new(:card_exhausted, "player", count, "copy-b"),
        Event.new(:card_exhausted, "enemy", count, "copy-a"),
        Event.new(:card_exhausted, "player", count),
        Event.new(:card_drawn, "player", count, "copy-a")
      ])

    assert Enum.all?(state.reactions.pending, &(&1.trigger == "all"))
    assert Map.get(state.reactions.turn_uses, "own", 0) == 0

    state =
      state
      |> Reactions.record(Event.new(:card_exhausted, "player", count, "copy-a"))
      |> Reactions.record(Event.new(:card_exhausted, "player", count, "copy-a"))

    assert Enum.count(state.reactions.pending, &(&1.trigger == "own")) == 1
    assert state.reactions.turn_uses["own"] == 1
    assert Codec.decode_trigger(Codec.encode_trigger(own)) == own
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "source-copy filters and bodies bind together without using definition names" do
    owner = Target.relative(:self)
    source = CardRef.relative(:source)

    template =
      Trigger.new(
        :card_drawn,
        CardMove.new(owner, source, :hand, :exhaust),
        actor: owner,
        card: source,
        resolution_condition: Condition.card_in(owner, source, :hand)
      )

    assert Codec.decode_trigger(Codec.encode_trigger(template)) == template
    assert Trigger.mechanics(template).card == %{binding: :source}
    assert_raise ArgumentError, fn -> Reactions.register(state(), "unbound", template) end
    bound = Trigger.bind_targets(template, %{self: "player", source_card: "copy-a"})

    initial =
      state()
      |> State.put_zones("player", Zones.new(hand: ["copy-a", "copy-b"]))
      |> Reactions.register("on-own-draw", bound)

    queued =
      Reactions.record_all(initial, [
        Event.new(:card_drawn, "player", Quantity.literal(:count, 1), "copy-b"),
        Event.new(:card_drawn, "player", Quantity.literal(:count, 1), "copy-a")
      ])

    [id] = Reactions.available(queued)

    assert queued.reactions.pending |> hd() |> Map.fetch!(:body) ==
             CardMove.new("player", "copy-a", :hand, :exhaust)

    {next, trace} = Reactions.resolve(queued, id)
    assert State.zones!(next, "player").hand == ["copy-b"]
    assert State.zones!(next, "player").exhaust == ["copy-a"]
    assert Reactions.preview(queued, id) == %{observation: State.observe(next), trace: trace}
    {moved, _} = CardMove.resolve(queued, CardMove.new("player", "copy-a", :hand, :discard))
    moved = Reactions.unregister(moved, "on-own-draw")
    {skipped, skipped_trace} = Reactions.resolve(moved, id)
    assert [%{op: :reaction_skipped}] = skipped_trace
    assert State.zones!(skipped, "player").discard == ["copy-a"]
  end

  test "serialized copy filters are required rather than silently widened to all cards" do
    trigger = Trigger.new(:card_exhausted, Program.sequence([]), card: "c")
    document = Codec.encode_trigger(trigger) |> :json.decode()
    assert document["schema_version"] == 30
    missing = put_in(document, ["payload"], Map.delete(document["payload"], "card"))

    assert_raise ArgumentError, fn ->
      Codec.decode_trigger(IO.iodata_to_binary(:json.encode(missing)))
    end

    old = Map.put(document, "schema_version", 2)

    assert_raise ArgumentError, fn ->
      Codec.decode_trigger(IO.iodata_to_binary(:json.encode(old)))
    end

    assert_raise ArgumentError, fn ->
      Trigger.new(:card_exhausted, Program.sequence([]), card: 42)
    end
  end
end
