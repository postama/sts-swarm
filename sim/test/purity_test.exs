defmodule Spire.PurityTest do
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
  alias Spire.Content.BoardGame.Cards.Purity
  @fixtures __DIR__ |> Path.join("fixtures/purity.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "eight Python hand scenarios compare all 127 legal choices, optional bounds and cleanup" do
    assert length(@fixtures["cases"]) == 8
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["results"]))) == 127

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          Purity.definitions() ++ [idle()],
          Map.new(example["held"], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["held"]], retained: example["held"])
        )

      action = Action.play_card(key)
      {waiting, _} = CardPlay.play(initial, catalog, "p", action)
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        next =
          if waiting.pending_choice do
            {next, trace} = Choices.resolve(waiting, result["selected"])

            assert Choices.preview(waiting, result["selected"]) == %{
                     observation: State.observe(next),
                     trace: trace
                   }

            next
          else
            waiting
          end

        zones = State.zones!(next, "p")
        assert zones.hand == result["hand"]
        assert zones.discard == result["discard"]
        assert zones.exhaust == result["exhaust"]
        assert zones.retained == result["retained"]
        assert State.actor!(next, "p").energy == result["energy"]
        assert TurnStats.get(next, "p").cards_exhausted == length(result["selected"]) + 1
        assert TurnStats.get(next, "p").skills_played == 1
      end
    end

    for c <- Purity.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
      assert c.character == nil
    end
  end

  test "two physical Sentinels trigger independently in the selected batch before Purity's cleanup window" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "dark" => "BGDark Embrace",
        "purity" => "BGPurity",
        "sentinel-a" => "BGSentinel",
        "sentinel-b" => "BGSentinel",
        "kept" => "idle",
        "a" => "idle",
        "b" => "idle",
        "c" => "idle"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "purity", "sentinel-a", "sentinel-b", "kept"],
          draw: ["a", "b", "c"],
          known_top: ["c", "b", "a"]
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("purity"))
    {queued, _} = Choices.resolve(waiting, ["sentinel-a", "sentinel-b"])
    assert State.zones!(queued, "p").hand == ["kept"]
    assert State.zones!(queued, "p").exhaust == ["sentinel-a", "sentinel-b", "purity"]
    assert State.actor!(queued, "p").energy == 0
    assert length(Reactions.available(queued)) == 4

    energy_ids =
      queued.reactions.pending |> Enum.filter(&(&1.body.op == :gain_energy)) |> Enum.map(& &1.id)

    assert length(energy_ids) == 2

    state =
      Enum.reduce(energy_ids, Codec.decode_state(Codec.encode_state(queued)), fn id, s ->
        {next, _} = Reactions.resolve(s, id)
        next
      end)

    state =
      Enum.reduce(Reactions.available(state), state, fn id, s ->
        {next, _} = Reactions.resolve(s, id)
        next
      end)

    [cleanup] = Reactions.available(state)
    {done, _} = Reactions.resolve(state, cleanup)
    assert State.actor!(done, "p").energy == 4
    assert State.zones!(done, "p").hand == ["kept", "c", "b", "a"]
    assert TurnStats.get(done, "p").cards_exhausted == 3
  end
end
