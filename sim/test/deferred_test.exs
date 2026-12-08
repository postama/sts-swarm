defmodule Spire.DeferredTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Condition,
    Deferred,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  defp state do
    State.new(%{"p" => Actor.new(:player, 10, 10, strength: 7), "e" => Actor.new(:enemy, 20, 20)})
    |> State.put_zones("p", Zones.new())
  end

  defp ending, do: Event.new(:turn_end, "p", Quantity.literal(:count, 1))

  test "captured capped changes expire once, preserve queued snapshots and survive worker exchange" do
    own = Target.relative(:self)
    change = Quantity.subtract(Quantity.resource(own, :strength), Quantity.saved(:strength))

    deferred =
      Deferred.new(
        Trigger.new(:turn_end, Effect.lose_strength(own, Quantity.saved(:strength)), actor: own)
      )

    rule =
      Program.snapshot(
        Quantity.resource(own, :strength),
        Program.sequence([
          Effect.gain_strength(own, Quantity.literal(:strength, 3)),
          Program.snapshot(change, deferred)
        ])
      )
      |> Program.bind_targets(%{self: "p"})

    {scheduled, trace} = Program.run(state(), Codec.decode_rule(Codec.encode_rule(rule)))
    assert State.actor!(scheduled, "p").strength == 8
    assert length(scheduled.reactions.one_shots) == 1

    assert Program.preview(state(), rule) == %{
             observation: State.observe(scheduled),
             trace: trace
           }

    queued =
      Codec.decode_state(Codec.encode_state(scheduled))
      |> Reactions.record_window([ending(), ending()])

    assert queued.reactions.one_shots == []
    assert queued.reactions.triggers == %{}
    [id] = Reactions.available(queued)
    {done, trace} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
    assert State.actor!(done, "p").strength == 7
    assert Reactions.preview(queued, id) == %{observation: State.observe(done), trace: trace}
    assert Reactions.available(Reactions.record(done, ending())) == []
  end

  test "failed occurrence predicates do not consume the one-shot and future event quantities remain scoped" do
    body = Effect.gain_energy("p", Quantity.as(:energy, Quantity.event_amount(:hp)))

    future =
      Trigger.new(:hp_lost, body,
        actor: "p",
        condition: Condition.compare(:gt, Quantity.event_amount(:hp), Quantity.literal(:hp, 1))
      )

    outer = Trigger.new(:block_gained, Deferred.new(future), actor: "p")

    initial =
      state()
      |> Reactions.register("outer", outer)
      |> Reactions.record(Event.new(:block_gained, "p", Quantity.literal(:block, 3)))

    [id] = Reactions.available(initial)
    {scheduled, _} = Reactions.resolve(initial, id)
    skipped = Reactions.record(scheduled, Event.new(:hp_lost, "p", Quantity.literal(:hp, 1)))
    assert length(skipped.reactions.one_shots) == 1
    assert Reactions.available(skipped) == []
    queued = Reactions.record(skipped, Event.new(:hp_lost, "p", Quantity.literal(:hp, 2)))
    [id] = Reactions.available(queued)
    {next, _} = Reactions.resolve(queued, id)
    assert State.actor!(next, "p").energy == 2
    assert next.reactions.one_shots == []
  end

  test "independent schedules share a choice window and remain independent across cloned workers" do
    rule =
      Program.sequence([
        Deferred.new(
          Trigger.new(:turn_end, Effect.gain_block("p", Quantity.literal(:block, 1)), actor: "p")
        ),
        Deferred.new(
          Trigger.new(:turn_end, Effect.gain_block("p", Quantity.literal(:block, 2)), actor: "p")
        )
      ])

    {scheduled, _} = Program.run(state(), rule)
    json = Codec.encode_state(scheduled)

    tasks =
      for _ <- 1..3 do
        Task.async(fn ->
          queued = Codec.decode_state(json) |> Reactions.record(ending())
          assert length(Reactions.available(queued)) == 2

          Enum.reduce(Enum.reverse(Reactions.available(queued)), queued, fn id, s ->
            {next, _} = Reactions.resolve(s, id)
            next
          end)
        end)
      end

    results = Task.await_many(tasks)
    assert length(Enum.uniq(results)) == 1
    assert State.actor!(hd(results), "p").block == 3
    assert length(scheduled.reactions.one_shots) == 2
  end

  test "unregister cancels future matching and exchange rejects missing or inconsistent one-shot metadata" do
    {scheduled, id} =
      Reactions.schedule(state(), Trigger.new(:turn_end, Program.sequence([]), actor: "p"))

    cancelled = Reactions.unregister(scheduled, id) |> Reactions.record(ending())
    assert cancelled.reactions.one_shots == []
    assert Reactions.available(cancelled) == []
    json = Codec.encode_state(scheduled) |> :json.decode()

    for bad <- [
          put_in(json, ["payload", "reactions", "one_shots"], ["missing"]),
          put_in(json, ["payload", "reactions", "next_schedule"], 0),
          update_in(json, ["payload", "reactions"], &Map.delete(&1, "one_shots"))
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(:json.encode(bad) |> IO.iodata_to_binary())
      end
    end
  end
end
