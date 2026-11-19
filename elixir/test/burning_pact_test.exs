defmodule Spire.BurningPactTest do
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
  alias Spire.Content.BoardGame.Cards.BurningPact
  @fixtures __DIR__ |> Path.join("fixtures/burning_pact.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "72 Python scenarios compare every legal Exhaust selection and subsequent draw" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(example["hand"] ++ example["draw"] ++ ["old-discard"], &{&1, "idle"})
        |> Map.put(key, key)

      catalog = Catalog.new(BurningPact.definitions() ++ [idle()], copies)

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)},
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key | example["hand"]],
            draw: example["draw"],
            discard: ["old-discard"],
            draw_blocked: example["blocked"],
            retained: example["hand"]
          )
        )

      action = Action.play_card(key)
      {waiting, _} = CardPlay.play(initial, catalog, "p", action)
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        {done, preview} =
          if waiting.pending_choice do
            {done, _} = Choices.resolve(waiting, result["selected"])
            {done, Choices.preview(waiting, result["selected"])}
          else
            {waiting, CardPlay.preview(initial, catalog, "p", action)}
          end

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.draw == result["draw"]
        assert zones.discard == result["discard"]
        assert zones.exhaust == result["exhaust"]
        assert zones.retained == result["retained"]
        assert zones.playing == []
        assert State.actor!(done, "p").energy == result["energy"]
        assert done.rng.state == result["rng_state"]
        assert TurnStats.get(done, "p").cards_exhausted == length(result["selected"])
        assert TurnStats.get(done, "p").skills_played == 1

        if example["blocked"] do
          assert preview.observation == State.observe(done)
        else
          assert preview.status == :requires_chance
          assert preview.observation.zones["p"].exhaust == result["selected"]
          assert preview.observation.zones["p"].playing == [key]
        end
      end
    end

    for c <- BurningPact.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "printed draws finish before Sentinel and Dark Embrace resolve from the chosen Exhaust" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "dark" => "BGDark Embrace",
        "pact" => "BGBurning Pact",
        "sentinel" => "BGSentinel",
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
          hand: ["dark", "pact", "sentinel", "old"],
          draw: ["a", "b", "c"],
          known_top: ["c", "b", "a"]
        )
      )

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dark"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("pact"))
    assert Choices.available(waiting) == [["sentinel"], ["old"]]

    {queued, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["sentinel"])

    assert Choices.preview(waiting, ["sentinel"]) == %{
             observation: State.observe(queued),
             trace: trace
           }

    assert State.zones!(queued, "p").hand == ["old", "c", "b"]
    assert State.zones!(queued, "p").exhaust == ["sentinel"]
    assert State.zones!(queued, "p").discard == ["pact"]
    assert State.actor!(queued, "p").energy == 0
    assert length(Reactions.available(queued)) == 2
    energy = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_energy))
    draw = Enum.find(queued.reactions.pending, &(&1.body.op == :draw))
    {state, _} = Reactions.resolve(queued, energy.id)
    {done, _} = Reactions.resolve(state, draw.id)
    assert State.actor!(done, "p").energy == 2
    assert State.zones!(done, "p").hand == ["old", "c", "b", "a"]
  end
end
