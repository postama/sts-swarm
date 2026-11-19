defmodule Spire.ConcentrateTest do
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
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Concentrate
  @fixtures __DIR__ |> Path.join("fixtures/concentrate.json") |> File.read!() |> :json.decode()

  test "18 Python scenarios compare every legal subset, ordered discards, bonus and Energy cap" do
    assert length(@fixtures["cases"]) == 18

    for example <- @fixtures["cases"] do
      key = example["key"]

      held =
        Enum.map(example["costs"], fn {id, cost} ->
          Card.new(id, Quantity.literal(:energy, cost), :skill, Program.sequence([]))
        end)

      catalog =
        Catalog.new(
          Concentrate.definitions() ++ held,
          Map.new([key | example["hand"]], &{&1, &1})
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["hand"]], retained: example["hand"])
        )

      action = Action.play_card(key)
      {waiting, _} = CardPlay.play(initial, catalog, "p", action)
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        done =
          if waiting.pending_choice do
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
        assert zones.discard == result["discard"]
        assert zones.exhaust == result["exhaust"]
        assert zones.retained == result["retained"]
        assert State.actor!(done, "p").energy == result["energy"]
        assert TurnStats.get(done, "p").manual_discards == result["manual_discards"]

        assert TurnStats.get(done, "p").discard_actions ==
                 if(result["selected"] == [], do: 0, else: 1)

        assert TurnStats.get(done, "p").skills_played == 1
      end
    end

    for c <- Concentrate.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "Reflex and After Image wait for the Energy reward and Exhaust cleanup" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "image" => "BGAfterImage",
        "concentrate" => "BGConcentrate+",
        "reflex" => "BGReflex",
        "other" => "idle",
        "a" => "idle",
        "b" => "idle"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["image", "concentrate", "reflex", "other"],
          draw: ["a", "b"],
          known_top: ["b", "a"]
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("image"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("concentrate"))

    {queued, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["reflex", "other"])

    assert State.actor!(queued, "p").energy == 3
    assert State.zones!(queued, "p").exhaust == ["concentrate"]
    assert State.zones!(queued, "p").discard == ["reflex", "other"]
    assert State.zones!(queued, "p").hand == []
    assert length(Reactions.available(queued)) == 2
    image = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_block))
    draw = Enum.find(queued.reactions.pending, &(&1.body.op == :draw))
    {state, _} = Reactions.resolve(queued, image.id)
    {done, trace} = Reactions.resolve(state, draw.id)
    assert Reactions.preview(state, draw.id) == %{observation: State.observe(done), trace: trace}
    assert State.actor!(done, "p").block == 1
    assert State.zones!(done, "p").hand == ["b", "a"]
  end
end
