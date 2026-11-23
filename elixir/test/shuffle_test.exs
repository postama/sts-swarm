defmodule Spire.ShuffleTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    CardRef,
    ChooseCards,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    Shuffle,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/shuffle.json") |> File.read!() |> :json.decode()

  defp state(draw, options \\ [], seed \\ 0) do
    State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)}, seed)
    |> State.put_zones("p", Zones.new([draw: draw] ++ options))
  end

  test "60 actual source shuffles match pile order and RNG across repeats, blocked draws and short piles" do
    assert length(@fixtures["cases"]) == 60

    for ex <- @fixtures["cases"] do
      initial =
        state(
          ex["draw"],
          [
            hand: ["held"],
            discard: ["old"],
            known_top: Enum.reverse(ex["draw"]),
            draw_blocked: ex["blocked"]
          ],
          ex["seed"]
        )
        |> Reactions.register(
          "watch",
          Trigger.new(
            :draw_pile_shuffled,
            Effect.gain_energy("p", Quantity.literal(:energy, 1))
          )
        )

      shuffle = Shuffle.new(Target.relative(:self)) |> Program.bind_targets(%{self: "p"})
      assert Codec.decode_rule(Codec.encode_rule(shuffle)) == shuffle
      rule = Program.repeat(Quantity.literal(:count, ex["repeats"]), shuffle)
      {done, trace} = Program.run(initial, rule)
      expected = ex["after"]
      zones = State.zones!(done, "p")
      assert zones.draw == expected["draw"]
      assert zones.hand == expected["hand"]
      assert zones.discard == expected["discard"]
      assert done.rng.state == expected["rng_state"]
      assert zones.known_draw == Enum.sort(ex["draw"])
      assert zones.known_top == if(length(ex["draw"]) == 1, do: ex["draw"], else: [])
      assert length(done.reactions.pending) == ex["repeats"]
      assert length(trace) == ex["repeats"]
      assert Enum.all?(trace, &(not Map.has_key?(&1, :draw) and not Map.has_key?(&1, :rng)))
      assert Codec.decode_state(Codec.encode_state(done)) == done
      preview = Program.preview(initial, rule)

      if length(ex["draw"]) > 1 do
        assert preview.status == :requires_chance
        assert preview.observation == State.observe(initial)
        assert preview.trace == []
      else
        assert preview == %{observation: State.observe(done), trace: trace}
      end
    end
  end

  test "search selection completes before a shuffle chance boundary and serializes the continuation" do
    one = Quantity.literal(:count, 1)
    chosen = CardMove.new("p", CardRef.relative(:chosen), :draw, :hand)
    rule = ChooseCards.new("p", :draw, one, one, chosen, after_selection: Shuffle.new("p"))
    {waiting, _} = Program.run(state(["c", "a", "b"]), rule)
    preview = Choices.preview(waiting, ["a"])
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :shuffle_draw_pile
    assert preview.observation.zones["p"].hand == ["a"]
    assert preview.observation.zones["p"].known_draw == ["b", "c"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["a"])
    assert State.zones!(done, "p").known_draw == ["b", "c"]
    assert State.zones!(done, "p").known_top == []
    assert State.zones!(done, "p").hand == ["a"]
    assert Program.preview(done, Effect.draw("p", one)).status == :requires_chance
  end

  test "unknown singleton is not revealed, known singleton retains its top, and policy is strict" do
    {unknown, _} = Program.run(state(["secret"]), Shuffle.new("p"))
    assert State.zones!(unknown, "p").known_draw == []
    assert State.zones!(unknown, "p").known_top == []
    {known, _} = Program.run(state(["a"], known_draw: ["a"]), Shuffle.new("p"))
    assert State.zones!(known, "p").known_top == ["a"]
    assert State.zones!(state(["a"], known_draw: ["a"]), "p").known_top == ["a"]

    assert Program.preview(known, Effect.draw("p", Quantity.literal(:count, 1))).observation.zones[
             "p"
           ].hand == ["a"]

    bad =
      :json.decode(Codec.encode_rule(Shuffle.new("p")))
      |> put_in(["payload", "reveal_order"], true)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end
end
