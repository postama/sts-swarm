defmodule Spire.DarkEmbraceTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, CardMove, Codec, PowerChange, Program, Quantity, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Powers.DarkEmbrace
  @fixtures __DIR__ |> Path.join("fixtures/dark_embrace.json") |> File.read!() |> :json.decode()

  test "six stacked Dark Embrace draw outcomes agree with the Python Power" do
    for example <- @fixtures["cases"] do
      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones("p", Zones.new(hand: ["source"], draw: example["draw"]))

      apply =
        PowerChange.new(
          :apply_power,
          "p",
          DarkEmbrace.definition(),
          Quantity.literal(:count, example["stacks"])
        )

      {applied, _} = Program.run(state, apply)
      assert Codec.decode_rule(Codec.encode_rule(apply)) == apply
      {queued, _} = Program.run(applied, CardMove.new("p", "source", :hand, :exhaust))
      [id] = Reactions.available(queued)
      assert Reactions.preview(queued, id).status == :requires_chance
      assert Codec.decode_state(Codec.encode_state(queued)) == queued
      {drawn, _} = Reactions.resolve(queued, id)
      assert State.zones!(drawn, "p").hand == example["after_hand"]
      assert State.zones!(drawn, "p").draw == example["after_draw"]
      assert State.zones!(drawn, "p").exhaust == example["after_exhaust"]
    end
  end
end
