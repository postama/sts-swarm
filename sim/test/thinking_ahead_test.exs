defmodule Spire.ThinkingAheadTest do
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
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.ThinkingAhead
  @fixtures __DIR__ |> Path.join("fixtures/thinking_ahead.json") |> File.read!() |> :json.decode()

  test "48 source scenarios cover post-draw topdeck choices, pile order, memory and RNG" do
    assert length(@fixtures["cases"]) == 48

    assert Enum.count(
             @fixtures["cases"],
             &(&1["classification"] == "printed_postdraw_topdeck_correction")
           ) == 12

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for c <- ThinkingAhead.definitions() do
      assert Cards.fetch!(c.key) == c
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(
          example["before_hand"] ++ example["before_draw"] ++ example["before_discard"],
          &{&1, "idle"}
        )
        |> Map.put(key, key)

      catalog = Catalog.new(ThinkingAhead.definitions() ++ [idle], copies)

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)},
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
      {waiting, _} = CardPlay.play(initial, catalog, "p", action)

      if not example["blocked"],
        do: assert(CardPlay.preview(initial, catalog, "p", action).status == :requires_chance)

      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting

      for result <- example["results"] do
        done =
          if waiting.pending_choice do
            assert State.zones!(waiting, "p").playing == [key]
            {done, trace} = Choices.resolve(waiting, result["selected"])

            assert Choices.preview(waiting, result["selected"]) == %{
                     observation: State.observe(done),
                     trace: trace
                   }

            done
          else
            waiting
          end

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.draw == result["draw"]
        assert zones.discard == result["discard"]
        assert zones.exhaust == result["exhaust"]
        assert zones.retained == result["retained"]
        remainder = result["draw"] -- result["selected"]

        inferred =
          if length(remainder) == 1 and hd(remainder) in example["before_discard"],
            do: remainder,
            else: []

        assert zones.known_top == result["selected"] ++ inferred
        assert State.actor!(done, "p").energy == result["energy"]
        assert done.rng.state == result["rng_state"]
      end
    end
  end

  test "ThinkingAhead finishes topdeck selection before Exhaust triggers Dark Embrace" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "embrace" => "BGDark Embrace",
        "thinking_ahead" => "BGThinking Ahead",
        "old" => "idle",
        "a" => "idle",
        "b" => "idle",
        "c" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["embrace", "thinking_ahead", "old"],
          draw: ["a", "b", "c"],
          retained: ["old"]
        )
      )

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("embrace"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("thinking_ahead"))
    assert Choices.available(waiting) == [["old"], ["c"], ["b"]]
    assert @fixtures["dark_embrace_timing"]["python_topdeck_choices"] == ["old", "c", "b", "a"]

    assert @fixtures["dark_embrace_timing"]["python_exhaust_before_topdeck"] == [
             "BGThinking Ahead"
           ]

    assert waiting.reactions.pending == []

    for selected <- ["old", "b"] do
      {queued, _} = Choices.resolve(waiting, [selected])
      assert State.zones!(queued, "p").known_top == [selected]
      assert State.zones!(queued, "p").exhaust == ["thinking_ahead"]
      [id] = Reactions.available(queued)
      {drawn, trace} = Reactions.resolve(queued, id)
      assert Reactions.preview(queued, id) == %{observation: State.observe(drawn), trace: trace}
      assert List.last(State.zones!(drawn, "p").hand) == selected
      assert State.zones!(drawn, "p").retained == if(selected == "old", do: [], else: ["old"])
      assert State.zones!(drawn, "p").known_top == []
    end
  end
end
