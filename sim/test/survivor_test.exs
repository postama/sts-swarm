defmodule Spire.SurvivorTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Survivor
  @fixtures __DIR__ |> Path.join("fixtures/survivor.json") |> File.read!() |> :json.decode()

  test "12 base/upgrade scenarios match Python choices with documented cleanup-order and Block-cap corrections" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          Survivor.definitions() ++ [idle],
          Map.put(Map.new(example["hand"], &{&1, "idle"}), key, key)
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3, block: example["block"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["hand"]], retained: example["hand"])
        )

      {waiting, trace} = CardPlay.play(initial, catalog, "p", Action.play_card(key))
      preview = CardPlay.preview(initial, catalog, "p", Action.play_card(key))
      assert preview.trace == trace
      assert preview.observation == State.observe(waiting)
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        done =
          if waiting.pending_choice do
            assert State.zones!(waiting, "p").playing == [key]
            {done, _} = Choices.resolve(waiting, result["selected"])
            done
          else
            waiting
          end

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.discard == result["discard"]
        assert Enum.sort(zones.discard) == Enum.sort(result["python_discard"])
        assert zones.retained == Enum.sort(result["hand"])
        assert State.actor!(done, "p").block == result["block"]
        assert State.actor!(done, "p").energy == result["energy"]
      end
    end
  end
end
