defmodule Spire.SeverSoulTest do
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
  alias Spire.Content.BoardGame.Cards.SeverSoul
  @fixtures __DIR__ |> Path.join("fixtures/sever_soul.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "96 Python scenarios compare every bounded Exhaust subset after modified damage" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          SeverSoul.definitions() ++ [idle()],
          Map.new(example["held"], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: 2,
              strength: example["strength"],
              weak: example["weak"]
            ),
          "e" =>
            Actor.new(:enemy, 40, 40, block: example["block"], vulnerable: example["vulnerable"])
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["held"]], retained: example["held"])
        )

      action = Action.play_card(key, "e")
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      assert CardPlay.preview(initial, catalog, "p", action).observation == State.observe(waiting)
      assert CardPlay.preview(initial, catalog, "p", action).trace == trace
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])
      if waiting.pending_choice, do: refute([] in selections)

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

        after_case = result["after"]
        zones = State.zones!(done, "p")
        assert zones.hand == after_case["hand"]
        assert zones.discard == after_case["discard"]
        assert zones.exhaust == after_case["exhaust"]
        assert zones.retained == after_case["retained"]

        assert {State.actor!(done, "e").hp, State.actor!(done, "e").block,
                State.actor!(done, "e").vulnerable} ==
                 {after_case["hp"], after_case["block"], after_case["vulnerable"]}

        assert {State.actor!(done, "p").energy, State.actor!(done, "p").weak} ==
                 {after_case["energy"], after_case["weak"]}
      end
    end

    for c <- SeverSoul.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "last-enemy victory skips Exhaust; another surviving enemy keeps the choice required" do
    for c <- SeverSoul.definitions(), other <- [false, true] do
      catalog =
        Catalog.new(SeverSoul.definitions() ++ [idle()], %{"copy" => c.key, "held" => "idle"})

      actors = %{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 1, 10)}
      actors = if other, do: Map.put(actors, "other", Actor.new(:enemy, 10, 10)), else: actors
      state = State.new(actors) |> State.put_zones("p", Zones.new(hand: ["copy", "held"]))
      {next, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))

      if other do
        assert Choices.available(next) == [["held"]]
        {done, _} = Choices.resolve(next, ["held"])
        assert State.zones!(done, "p").exhaust == ["held"]
      else
        assert State.outcome(next) == :won
        assert next.pending_choice == nil
        assert State.zones!(next, "p").hand == ["held"]
        assert State.zones!(next, "p").discard == ["copy"]
        assert State.zones!(next, "p").exhaust == []
        raw = Enum.find(@fixtures["lethal"], &(&1["key"] == c.key))
        assert raw["python"]["exhaust"] == ["held"]
      end
    end
  end

  test "the upgrade allows one or two Exhausts, then queues distinct Sentinel and Dark Embrace abilities" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "dark" => "BGDark Embrace",
        "soul" => "BGSever Soul+",
        "sentinel-a" => "BGSentinel",
        "sentinel-b" => "BGSentinel",
        "held" => "idle",
        "a" => "idle",
        "b" => "idle"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 4), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "soul", "sentinel-a", "sentinel-b", "held"],
          draw: ["a", "b"],
          known_top: ["b", "a"]
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("soul", "e"))
    assert ["sentinel-a"] in Choices.available(waiting)
    assert ["sentinel-a", "sentinel-b"] in Choices.available(waiting)
    {queued, _} = Choices.resolve(waiting, ["sentinel-a", "sentinel-b"])
    assert State.actor!(queued, "e").hp == 16
    assert State.actor!(queued, "p").energy == 0
    assert State.zones!(queued, "p").discard == ["soul"]
    assert length(Reactions.available(queued)) == 4

    done =
      Enum.reduce(
        Reactions.available(queued),
        Codec.decode_state(Codec.encode_state(queued)),
        fn id, s ->
          {next, _} = Reactions.resolve(s, id)
          next
        end
      )

    assert State.actor!(done, "p").energy == 4
    assert State.zones!(done, "p").hand == ["held", "b", "a"]
  end
end
