defmodule Spire.TimedPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    Codec,
    Effect,
    Event,
    Power,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    TimedPower,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/timed_power.json") |> File.read!() |> :json.decode()
  defp initial(seed \\ 0) do
    State.new(
      %{"p" => Actor.new(:player, 10, 10, energy: 0), "e" => Actor.new(:enemy, 20, 20)},
      seed
    )
    |> State.put_zones("p", Zones.new(powers: ["a", "b"]))
  end

  defp ability(event) do
    own = Target.relative(:self)

    Power.new("probe", [
      Trigger.new(event, Effect.gain_energy(own, Quantity.literal(:energy, 1)), actor: own)
    ])
  end

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, trace} = Reactions.resolve(state, id)
        assert Reactions.preview(state, id) == %{observation: State.observe(next), trace: trace}
        assert Codec.decode_state(Codec.encode_state(next)) == next
        drain(next)
    end
  end

  test "60 Python countdown scenarios verify both timings and all activation policies" do
    assert length(@fixtures["cases"]) == 60

    for example <- @fixtures["cases"] do
      event = String.to_existing_atom(example["event"])
      activation = String.to_existing_atom(example["activation"])

      state =
        Enum.reduce(example["durations"], initial(example["seed"]), fn n, current ->
          rule =
            TimedPower.new(
              "p",
              ability(event),
              Quantity.literal(:count, n),
              Program.sequence([]),
              activation
            )

          assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

          assert Program.mechanics(%{rule | power: %{rule.power | key: "renamed"}}) ==
                   Program.mechanics(rule)

          {next, trace} = Program.run(current, rule)

          assert Program.preview(current, rule) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        end)

      Enum.reduce(example["checkpoints"], state, fn expected, current ->
        actor = State.actor!(current, "p")

        current =
          State.put_actor(current, "p", %{actor | energy: 0})
          |> Reactions.record(Event.new(event, "p", Quantity.literal(:count, 1)))

        next = drain(Codec.decode_state(Codec.encode_state(current)))
        assert State.actor!(next, "p").energy == expected["energy"]
        assert length(next.reactions.one_shots) == length(expected["remaining"])
        assert next.rng.state == expected["rng_state"]
        next
      end)
    end
  end

  test "each physical copy expires independently, after its final callback" do
    rule = fn copy, n ->
      TimedPower.new(
        "p",
        ability(:turn_start),
        Quantity.literal(:count, n),
        CardMove.new("p", copy, :powers, :exhaust)
      )
    end

    {state, _} = Program.run(initial(), Program.sequence([rule.("a", 1), rule.("b", 2)]))
    queued = Reactions.record(state, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
    [a, b] = Reactions.available(queued)
    {state, _} = Reactions.resolve(queued, b)
    assert State.zones!(state, "p").powers == ["a", "b"]
    {state, _} = Reactions.resolve(state, a)
    assert State.zones!(state, "p").exhaust == ["a"]
    assert State.zones!(state, "p").powers == ["b"]

    state =
      state
      |> Reactions.record(Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
      |> drain()

    assert State.zones!(state, "p").exhaust == ["a", "b"]
    assert State.actor!(state, "p").energy == 3
    assert state.reactions.one_shots == []
  end

  test "countdown cannot be consumed by an unrelated event or owner" do
    {state, _} =
      Program.run(
        initial(),
        TimedPower.new(
          "p",
          ability(:turn_start),
          Quantity.literal(:count, 1),
          Program.sequence([])
        )
      )

    state =
      state
      |> Reactions.record(Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
      |> Reactions.record(Event.new(:turn_start, "e", Quantity.literal(:count, 1)))

    assert Reactions.available(state) == []
    assert length(state.reactions.one_shots) == 1

    assert_raise ArgumentError, fn ->
      Program.run(
        initial(),
        TimedPower.new(
          "p",
          ability(:turn_start),
          Quantity.literal(:count, 0),
          Program.sequence([])
        )
      )
    end
  end

  test "hidden callback draw stops preview before final physical-source expiry" do
    own = Target.relative(:self)

    power =
      Power.new("draw", [
        Trigger.new(:turn_start, Effect.draw(own, Quantity.literal(:count, 1)), actor: own)
      ])

    initial = State.put_zones(initial(), "p", Zones.new(powers: ["a"], draw: ["hidden"]))

    rule =
      TimedPower.new(
        "p",
        power,
        Quantity.literal(:count, 1),
        CardMove.new("p", "a", :powers, :exhaust)
      )

    {scheduled, _} = Program.run(initial, rule)
    queued = Reactions.record(scheduled, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(queued)
    preview = Reactions.preview(queued, id)
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].powers == ["a"]
    assert preview.observation.zones["p"].hand == []
    {done, _} = Reactions.resolve(queued, id)
    assert State.zones!(done, "p").hand == ["hidden"]
    assert State.zones!(done, "p").powers == []
    assert State.zones!(done, "p").exhaust == ["a"]
  end

  test "expiry cleanup survives lethal callbacks while later ordinary effects stop" do
    own = Target.relative(:self)
    damage = Effect.damage(Spire.EnemySelection.all(), Quantity.literal(:damage, 100))

    power =
      Power.new("lethal", [
        Trigger.new(
          :turn_end,
          damage,
          actor: own
        )
      ])

    expiry =
      Program.sequence([
        CardMove.new("p", "a", :powers, :exhaust, :expiry),
        Effect.lose_hp("p", Quantity.literal(:hp, 3))
      ])

    rule = TimedPower.new("p", power, Quantity.literal(:count, 1), expiry, :expiry_only)
    {state, _} = Program.run(initial(), rule)
    state = Reactions.record(state, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(state)
    {done, trace} = Reactions.resolve(state, id, combat: true)
    assert State.outcome(done) == :won
    assert State.zones!(done, "p").exhaust == ["a"]
    assert State.zones!(done, "p").powers == ["b"]
    assert State.actor!(done, "p").hp == 10

    assert Reactions.preview(state, id, combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert_raise ArgumentError, fn -> CardMove.new("p", "a", :hand, :exhaust, :expiry) end
  end
end
