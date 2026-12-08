defmodule Spire.SubtractQuantityTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Program, Quantity, State, Target, Zones}

  defp state do
    State.new(%{"p" => Actor.new(:player, 7, 10), "e" => Actor.new(:enemy, 20, 20)})
    |> State.put_zones(
      "p",
      Zones.new(hand: ["held"], draw: ["a", "b", "c"], known_top: ["c", "b"])
    )
  end

  test "a missing-HP expression heals exactly the current deficit and remains numeric and typed" do
    own = Target.relative(:self)
    missing = Quantity.subtract(Quantity.resource(own, :max_hp), Quantity.resource(own, :hp))
    rule = Effect.heal(own, missing) |> Program.bind_targets(%{self: "p"})
    {next, trace} = Program.run(state(), Codec.decode_rule(Codec.encode_rule(rule)))
    assert State.actor!(next, "p").hp == 10
    assert Program.preview(state(), rule) == %{observation: State.observe(next), trace: trace}
    assert Enum.at(trace, 0).amount == 3
    {again, trace} = Program.run(next, rule)
    assert State.actor!(again, "p").hp == 10
    assert Enum.at(trace, 0).amount == 0
  end

  test "draw deficits evaluate once and partial known previews preserve the literal remainder" do
    count = Quantity.subtract(Quantity.literal(:count, 4), Quantity.resource("p", :hand_count))
    rule = Effect.draw("p", count)
    {next, trace} = Program.run(state(), rule)
    assert State.zones!(next, "p").hand == ["held", "c", "b", "a"]
    assert hd(trace).amount == 3
    preview = Program.preview(state(), rule)
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].hand == ["held", "c", "b"]
    assert preview.blocked_effect.amount == %{op: :literal, unit: :count, value: 1}

    no_draw =
      Effect.draw(
        "p",
        Quantity.subtract(Quantity.literal(:count, 0), Quantity.resource("p", :hand_count))
      )

    {same, _} = Program.run(state(), no_draw)
    assert same == state()
  end

  test "saved, event and selection bindings traverse subtraction without mixing their scopes" do
    quantity =
      Quantity.subtract(
        Quantity.add(Quantity.event_amount(:count), Quantity.saved(:count)),
        Quantity.selection_count()
      )

    bound =
      quantity
      |> Quantity.bind(Quantity.literal(:count, 3))
      |> Quantity.bind_context(%{saved_quantity: Quantity.literal(:count, 4), selection_count: 2})

    assert Quantity.evaluate(bound, state()) == 5
    assert Quantity.evaluate(Quantity.subtract(Quantity.literal(:count, 1), bound), state()) == 0

    assert_raise FunctionClauseError, fn ->
      Quantity.subtract(Quantity.literal(:hp, 1), Quantity.literal(:count, 1))
    end
  end

  test "serialized subtraction requires its zero floor and consistent units" do
    rule = Effect.heal("p", Quantity.subtract(Quantity.literal(:hp, 3), Quantity.literal(:hp, 1)))
    encoded = Codec.encode_rule(rule) |> :json.decode()

    for bad <- [
          put_in(encoded, ["payload", "amount", "floor"], -1),
          put_in(encoded, ["payload", "amount", "unit"], "count"),
          update_in(encoded, ["payload", "amount"], &Map.delete(&1, "floor"))
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(:json.encode(bad) |> IO.iodata_to_binary())
      end
    end
  end
end
