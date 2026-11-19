defmodule Spire.DrawTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Condition, Effect, Program, Quantity, Resolver, State, Zones}
  @fixtures __DIR__ |> Path.join("fixtures/draw.json") |> File.read!() |> :json.decode()

  defp state(zones, seed \\ 0) do
    State.new(%{"player" => Actor.new(:player, 5, 10)}, seed)
    |> State.put_zones("player", zones)
  end

  test "draw order, exhaustion, reshuffle and RNG consumption match Python" do
    for example <- @fixtures["cases"] do
      state =
        state(Zones.new(draw: example["draw"], discard: example["discard"]), example["seed"])

      effect = Effect.draw("player", Quantity.literal(:count, example["count"]))
      {next, result} = Resolver.resolve(state, effect)
      zones = State.zones!(next, "player")
      assert result.cards == example["cards"]
      assert zones.draw == example["after_draw"]
      assert zones.hand == example["after_hand"]
      assert zones.discard == example["after_discard"]
      assert next.rng.state == example["rng_state"]
    end
  end

  test "playing card stays outside the reshuffle, with no maximum hand size" do
    state = state(Zones.new(discard: ["a", "b"], playing: ["draw-card"], hand: ["old-card"]))
    {next, result} = Resolver.resolve(state, Effect.draw("player", Quantity.literal(:count, 100)))
    zones = State.zones!(next, "player")
    assert length(zones.hand) == 3
    assert zones.playing == ["draw-card"]
    refute "draw-card" in result.cards
    assert result.reshuffles == 1
    assert State.zones!(state, "player").discard == ["a", "b"]
  end

  test "draw prevention and zero draws consume no RNG and have deterministic previews" do
    for {blocked, count} <- [{true, 2}, {false, 0}] do
      state = state(Zones.new(draw: ["a"], discard: ["b"], draw_blocked: blocked))
      effect = Effect.draw("player", Quantity.literal(:count, count))
      {next, result} = Resolver.resolve(state, effect)
      assert next == state
      assert result.cards == []
      assert Resolver.preview(state, effect) == result
    end
  end

  test "hidden order and future shuffle RNG cannot influence a visible preview" do
    a = state(Zones.new(draw: ["a", "b"], discard: ["c", "d"]), 0)
    b = state(Zones.new(draw: ["b", "a"], discard: ["c", "d"]), 42)
    draw = Effect.draw("player", Quantity.literal(:count, 3))
    assert State.observe(a) == State.observe(b)
    assert Resolver.preview(a, draw) == Resolver.preview(b, draw)
    assert Resolver.preview(a, draw).status == :requires_chance

    gain = Effect.gain_block("player", Quantity.literal(:block, 2))
    heal = Effect.heal("player", Quantity.literal(:hp, 5))
    program = Program.sequence([gain, draw, heal])
    preview = Program.preview(a, program)
    assert preview == Program.preview(b, program)
    assert preview.status == :requires_chance
    assert Enum.map(preview.trace, & &1.op) == [:gain_block]
    assert preview.observation.actors["player"].hp == 5
    assert preview.observation.zones["player"].hand == []
    assert preview.blocked_effect.op == :draw
  end

  test "nested branches and repetitions also stop before hidden draws" do
    state = state(Zones.new(draw: ["secret"]))
    draw = Effect.draw("player", Quantity.literal(:count, 1))
    yes = Condition.compare(:eq, Quantity.literal(:count, 1), Quantity.literal(:count, 1))
    program = Program.repeat(Quantity.literal(:count, 2), Program.conditional(yes, draw))
    assert Program.preview(state, program).status == :requires_chance
    assert Program.preview(state, program).trace == []
    assert_raise ArgumentError, fn -> Zones.new(draw: ["copy"], hand: ["copy"]) end
  end
end
