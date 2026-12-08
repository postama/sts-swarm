defmodule Spire.AfterImageTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    CardRef,
    ChooseCards,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.AfterImage
  @fixtures __DIR__ |> Path.join("fixtures/after_image.json") |> File.read!() |> :json.decode()

  test "18 Python Power cases verify one stack-scaled trigger per action, not per discarded card" do
    for example <- @fixtures["cases"] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, block: example["block"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

      apply =
        PowerChange.new(
          :apply_power,
          "p",
          AfterImage.definition(),
          Quantity.literal(:count, example["stacks"])
        )

      {applied, _} = Program.run(initial, apply)
      assert Codec.decode_rule(Codec.encode_rule(apply)) == apply

      choice =
        ChooseCards.new(
          "p",
          :hand,
          Quantity.literal(:count, 0),
          Quantity.literal(:count, 2),
          CardMove.new("p", CardRef.relative(:chosen), :hand, :discard, :manual_discard),
          timing: :simultaneous
        )

      {waiting, _} = Program.run(applied, choice)
      {queued, _} = Choices.resolve(waiting, example["selected"])
      assert State.actor!(queued, "p").block == example["block"]
      assert length(Reactions.available(queued)) == if(example["selected"] == [], do: 0, else: 1)

      next =
        case Reactions.available(queued) do
          [] ->
            queued

          [id] ->
            {next, trace} = Reactions.resolve(queued, id)

            assert Reactions.preview(queued, id) == %{
                     observation: State.observe(next),
                     trace: trace
                   }

            next
        end

      assert State.actor!(next, "p").block == example["after_block"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert Codec.decode_state(Codec.encode_state(queued)) == queued
    end
  end
end
