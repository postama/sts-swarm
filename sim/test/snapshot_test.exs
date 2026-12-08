defmodule Spire.SnapshotTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    CardRef,
    ChooseCards,
    Choices,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    State,
    Zones
  }

  defp initial do
    State.new(%{"p" => Actor.new(:player, 10, 20, block: 3), "e" => Actor.new(:enemy, 20, 20)})
  end

  test "snapshot preserves typed values while later resource reads stay live" do
    rule =
      Program.snapshot(
        Quantity.resource("p", :block),
        Program.sequence([
          Effect.lose_block("p", Quantity.literal(:block, 2)),
          Effect.gain_energy("p", Quantity.as(:energy, Quantity.saved(:block))),
          Effect.lose_hp("p", Quantity.as(:hp, Quantity.resource("p", :block)))
        ])
      )

    {next, trace} = Program.run(initial(), Codec.decode_rule(Codec.encode_rule(rule)))

    assert {State.actor!(next, "p").block, State.actor!(next, "p").energy,
            State.actor!(next, "p").hp} == {1, 3, 9}

    assert Program.preview(initial(), rule) == %{observation: State.observe(next), trace: trace}

    assert Program.mechanics(rule).quantity == %{
             op: :resource,
             unit: :block,
             actor: "p",
             resource: :block
           }
  end

  test "nested snapshots shadow only their bodies and can read the enclosing saved value" do
    saved = Quantity.saved(:block)

    rule =
      Program.snapshot(
        Quantity.resource("p", :block),
        Program.sequence([
          Effect.lose_block("p", Quantity.literal(:block, 1)),
          Program.snapshot(
            Quantity.add(saved, Quantity.literal(:block, 1)),
            Effect.gain_energy("p", Quantity.as(:energy, saved))
          ),
          Program.conditional(
            Condition.compare(:eq, saved, Quantity.literal(:block, 3)),
            Effect.gain_block("p", saved)
          )
        ])
      )

    {next, _} = Program.run(initial(), rule)
    assert {State.actor!(next, "p").block, State.actor!(next, "p").energy} == {5, 4}
  end

  test "saved counts survive a serialized choice continuation without being recomputed" do
    state =
      State.put_zones(
        initial(),
        "p",
        Zones.new(hand: ["a", "b"], draw: ["c", "d"], known_top: ["d", "c"])
      )

    count = Quantity.literal(:count, 1)

    rule =
      Program.snapshot(
        Quantity.resource("p", :hand_count),
        Program.sequence([
          ChooseCards.new(
            "p",
            :hand,
            count,
            count,
            CardMove.new("p", CardRef.relative(:chosen), :hand, :discard, :manual_discard)
          ),
          Effect.draw("p", Quantity.saved(:count)),
          Effect.gain_block("p", Quantity.as(:block, Quantity.saved(:count)))
        ])
      )

    {waiting, _} = Program.run(state, rule)
    waiting = Codec.decode_state(Codec.encode_state(waiting))
    {next, trace} = Choices.resolve(waiting, ["a"])
    assert State.zones!(next, "p").hand == ["b", "d", "c"]
    assert State.actor!(next, "p").block == 5
    assert Choices.preview(waiting, ["a"]) == %{observation: State.observe(next), trace: trace}
  end

  test "missing snapshots and incompatible units fail explicitly; event binding remains separate" do
    assert_raise ArgumentError, fn -> Quantity.evaluate(Quantity.saved(:count), initial()) end

    assert_raise ArgumentError, fn ->
      Program.run(
        initial(),
        Program.snapshot(
          Quantity.literal(:count, 2),
          Effect.gain_block("p", Quantity.saved(:block))
        )
      )
    end

    rule =
      Program.snapshot(
        Quantity.event_amount(:hp),
        Effect.gain_block("p", Quantity.as(:block, Quantity.saved(:hp)))
      )

    rule = rule |> Program.bind(Quantity.literal(:hp, 2)) |> Program.bind_targets(%{})
    {next, _} = Program.run(initial(), rule)
    assert State.actor!(next, "p").block == 5
    json = Codec.encode_rule(rule) |> :json.decode()
    bad = put_in(json, ["payload", "quantity", "extra"], true)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end
end
