defmodule Spire.FiendFireTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.FiendFire
  @fixtures __DIR__ |> Path.join("fixtures/fiend_fire.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "96 Python plays agree on exhausted counts, grouped modifiers and physical cleanup" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      key = example["key"]
      copies = Map.new(example["hand"], &{&1, "idle"}) |> Map.put(key, key)
      catalog = Catalog.new(FiendFire.definitions() ++ [idle()], copies)

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: 2,
              strength: example["strength"],
              weak: example["weak"]
            ),
          "e" =>
            Actor.new(:enemy, 100, 100,
              block: example["block"],
              vulnerable: example["vulnerable"]
            )
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["hand"]], retained: example["hand"])
        )

      action = Action.play_card(key, "e")
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      after_case = example["after"]

      assert {State.actor!(next, "e").hp, State.actor!(next, "e").block,
              State.actor!(next, "e").vulnerable} ==
               {after_case["hp"], after_case["block"], after_case["vulnerable"]}

      assert State.actor!(next, "p").weak == after_case["weak"]
      assert State.actor!(next, "p").energy == after_case["energy"]
      zones = State.zones!(next, "p")
      assert zones.exhaust == after_case["exhaust"]
      assert zones.hand == after_case["hand"]
      assert zones.discard == after_case["discard"]
      assert zones.retained == []
      assert TurnStats.get(next, "p").cards_exhausted == after_case["exhausted"]
      assert TurnStats.get(next, "p").hits_dealt == example["count"]
      assert TurnStats.get(next, "p").attacks_played == 1

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(next),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(next)) == next
    end

    for c <- FiendFire.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "all hand copies Exhaust before a lethal first hit, and cleanup still Exhausts Fiend Fire" do
    for c <- FiendFire.definitions() do
      catalog =
        Catalog.new(FiendFire.definitions() ++ [idle()], %{
          "copy" => c.key,
          "a" => "idle",
          "b" => "idle",
          "c" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2, weak: 1),
          "e" => Actor.new(:enemy, 1, 10, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy", "a", "b", "c"]))

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.outcome(done) == :won
      assert State.zones!(done, "p").exhaust == ["a", "b", "c", "copy"]
      assert TurnStats.get(done, "p").hits_dealt == 1
      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert State.actor!(done, "p").weak == 0
      assert State.actor!(done, "e").vulnerable == 0
    end
  end

  test "Sentinel and Dark Embrace wait until the captured hit group and cleanup complete" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "dark" => "BGDark Embrace",
        "fiend" => "BGFiend Fire",
        "sentinel" => "BGSentinel",
        "held" => "idle",
        "a" => "idle",
        "b" => "idle",
        "c" => "idle"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 5), "e" => Actor.new(:enemy, 50, 50)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "fiend", "sentinel", "held"],
          draw: ["a", "b", "c"],
          known_top: ["c", "b", "a"]
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
    {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("fiend", "e"))
    assert State.zones!(queued, "p").hand == []
    assert State.zones!(queued, "p").exhaust == ["sentinel", "held", "fiend"]
    assert State.actor!(queued, "e").hp == 48
    assert State.actor!(queued, "p").energy == 1
    assert length(Reactions.available(queued)) == 3

    assert CardPlay.preview(state, catalog, "p", Action.play_card("fiend", "e")) == %{
             observation: State.observe(queued),
             trace: trace
           }

    energy = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_energy))
    {state, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), energy.id)

    state =
      Enum.reduce(Reactions.available(state), state, fn id, s ->
        {next, _} = Reactions.resolve(s, id)
        next
      end)

    [last] = Reactions.available(state)
    {done, _} = Reactions.resolve(state, last)
    assert State.actor!(done, "p").energy == 3
    assert State.zones!(done, "p").hand == ["c", "b", "a"]
    assert TurnStats.get(done, "p").cards_exhausted == 3
    assert TurnStats.get(done, "p").hits_dealt == 2
  end
end
