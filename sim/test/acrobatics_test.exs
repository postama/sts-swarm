defmodule Spire.AcrobaticsTest do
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
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Acrobatics
  @fixtures __DIR__ |> Path.join("fixtures/acrobatics.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "72 Python scenarios compare every post-draw discard selection and retained memory" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(
          example["before_hand"] ++ example["before_draw"] ++ example["before_discard"],
          &{&1, "idle"}
        )
        |> Map.put(key, key)

      catalog = Catalog.new(Acrobatics.definitions() ++ [idle()], copies)

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 10, 10)},
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key | example["before_hand"]],
            draw: example["before_draw"],
            discard: example["before_discard"],
            draw_blocked: example["blocked"],
            retained: example["before_hand"]
          )
        )

      action = Action.play_card(key)
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      preview = CardPlay.preview(initial, catalog, "p", action)

      if example["blocked"] do
        assert preview.observation == State.observe(waiting)
        assert preview.trace == trace
      else
        assert preview.status == :requires_chance
      end

      for result <- example["results"] do
        done =
          if waiting.pending_choice do
            {done, events} = Choices.resolve(waiting, result["selected"])

            assert Choices.preview(waiting, result["selected"]) == %{
                     observation: State.observe(done),
                     trace: events
                   }

            done
          else
            waiting
          end

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.draw == result["draw"]
        assert zones.discard == result["discard"]
        assert Enum.sort(zones.discard) == Enum.sort(result["python_discard"])
        assert zones.retained == result["retained"]
        assert zones.playing == []
        assert State.actor!(done, "p").energy == result["energy"]
        assert done.rng.state == result["rng_state"]
        assert TurnStats.get(done, "p").manual_discards == result["manual_discards"]

        assert TurnStats.get(done, "p").discard_actions ==
                 if(result["selected"] == [], do: 0, else: 1)

        assert TurnStats.get(done, "p").skills_played == 1
      end
    end

    for c <- Acrobatics.definitions() do
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
      assert Codec.decode_card(Codec.encode_card(c)) == c
    end
  end

  test "known top cards yield exact choices; a partial known prefix stops before hidden draws" do
    for {card, count} <- [{Acrobatics.base(), 3}, {Acrobatics.upgraded(), 4}] do
      copies = Map.new(["old", "a", "b", "c", "d"], &{&1, "idle"}) |> Map.put("copy", card.key)
      catalog = Catalog.new(Acrobatics.definitions() ++ [idle()], copies)

      for known <- [["d", "c", "b", "a"], ["d"]] do
        initial =
          State.new(%{
            "p" => Actor.new(:player, 10, 10, energy: 1),
            "e" => Actor.new(:enemy, 10, 10)
          })
          |> State.put_zones(
            "p",
            Zones.new(hand: ["copy", "old"], draw: ["a", "b", "c", "d"], known_top: known)
          )

        preview = CardPlay.preview(initial, catalog, "p", Action.play_card("copy"))

        if length(known) == 4 do
          {waiting, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))

          assert preview == %{
                   status: :requires_choice,
                   observation: State.observe(waiting),
                   trace: trace
                 }

          assert Choices.available(waiting) == Enum.map(["old" | Enum.take(known, count)], &[&1])
        else
          assert preview.status == :requires_chance
          assert preview.observation.zones["p"].hand == ["old", "d"]
          assert preview.observation.zones["p"].known_top == []
          assert preview.observation.zones["p"].draw_count == 3
          assert preview.observation.pending_choice == nil
        end

        assert State.zones!(initial, "p").draw == ["a", "b", "c", "d"]
      end
    end
  end
end
