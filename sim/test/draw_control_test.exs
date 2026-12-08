defmodule Spire.DrawControlTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    Codec,
    DrawControl,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  defp initial,
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)}, 42)
      |> State.put_zones("p", Zones.new(draw: ["a", "b"], known_top: ["b"]))

  test "blocking ordinary draws preserves known cards and RNG; clearing permits a known draw" do
    rule =
      Program.sequence([
        DrawControl.new(Target.relative(:self), true),
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 2))
      ])
      |> Program.bind_targets(%{self: "p"})
      |> Program.bind(Quantity.literal(:count, 9))
      |> Program.bind_context(%{})

    {blocked, trace} = Program.run(initial(), Codec.decode_rule(Codec.encode_rule(rule)))
    assert State.zones!(blocked, "p") == %{State.zones!(initial(), "p") | draw_blocked: true}
    assert blocked.rng == initial().rng
    assert List.last(trace).drawn == 0

    assert Program.preview(initial(), rule) == %{
             observation: State.observe(blocked),
             trace: trace
           }

    allow =
      Program.sequence([
        DrawControl.new("p", false),
        Effect.draw("p", Quantity.literal(:count, 1))
      ])

    {drawn, trace} = Program.run(Codec.decode_state(Codec.encode_state(blocked)), allow)
    assert State.zones!(drawn, "p").hand == ["b"]
    assert State.zones!(drawn, "p").draw == ["a"]
    assert Program.preview(blocked, allow) == %{observation: State.observe(drawn), trace: trace}
  end

  test "direct movement from a known draw position remains a movement rather than a draw" do
    rule = Program.sequence([DrawControl.new("p", true), CardMove.new("p", "b", :draw, :hand)])
    {next, trace} = Program.run(initial(), rule)
    assert State.zones!(next, "p").hand == ["b"]
    assert State.zones!(next, "p").draw_blocked
    assert Program.preview(initial(), rule) == %{observation: State.observe(next), trace: trace}
  end

  test "worker exchange requires the explicit reset boundary and a real boolean" do
    json = Codec.encode_rule(DrawControl.new("p", true)) |> :json.decode()

    for bad <- [
          put_in(json, ["payload", "blocked"], 1),
          put_in(json, ["payload", "expires"], "turn_start"),
          update_in(json, ["payload"], &Map.delete(&1, "expires"))
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(:json.encode(bad) |> IO.iodata_to_binary())
      end
    end
  end
end
