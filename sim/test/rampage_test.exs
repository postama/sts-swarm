defmodule Spire.RampageTest do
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
  alias Spire.Content.BoardGame.Cards.Rampage
  @fixtures __DIR__ |> Path.join("fixtures/rampage.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "144 Python scenarios compare each Exhaust choice, live pile damage and attack modifiers" do
    assert length(@fixtures["cases"]) == 144

    for example <- @fixtures["cases"] do
      key = example["key"]
      copies = Map.new(example["held"] ++ example["exhaust"], &{&1, "idle"}) |> Map.put(key, key)
      catalog = Catalog.new(Rampage.definitions() ++ [idle()], copies)

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: 1,
              strength: example["strength"],
              weak: example["weak"]
            ),
          "e" =>
            Actor.new(:enemy, 40, 40, block: example["block"], vulnerable: example["vulnerable"])
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key | example["held"]],
            exhaust: example["exhaust"],
            retained: example["held"]
          )
        )

      action = Action.play_card(key, "e")
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      assert CardPlay.preview(initial, catalog, "p", action).observation == State.observe(waiting)
      assert CardPlay.preview(initial, catalog, "p", action).trace == trace
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      choices = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert choices == Enum.map(example["results"], & &1["selected"])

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

        assert {State.actor!(done, "e").hp, State.actor!(done, "e").block,
                State.actor!(done, "e").vulnerable} ==
                 {result["hp"], result["block"], result["vulnerable"]}

        assert {State.actor!(done, "p").weak, State.actor!(done, "p").energy} ==
                 {result["weak"], result["energy"]}

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.discard == result["discard"]
        assert zones.exhaust == result["exhaust"]
        assert zones.retained == result["retained"]
      end
    end

    for c <- Rampage.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "the upgrade's chosen Exhaust occurs before a lethal hit and remains in the pile" do
    for c <- Rampage.definitions() do
      catalog =
        Catalog.new(Rampage.definitions() ++ [idle()], %{
          "copy" => c.key,
          "held" => "idle",
          "old" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 1, 10)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy", "held"], exhaust: ["old"]))

      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))

      done =
        if waiting.pending_choice do
          assert State.actor!(waiting, "e").hp == 1
          {done, _} = Choices.resolve(waiting, ["held"])
          assert State.zones!(done, "p").exhaust == ["old", "held"]
          done
        else
          assert State.zones!(waiting, "p").exhaust == ["old"]
          waiting
        end

      assert State.outcome(done) == :won
      assert State.zones!(done, "p").discard == ["copy"]
    end
  end

  test "Sentinel and Dark Embrace wait for the hit, while a later Rampage reads the same updated pile" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "dark" => "BGDark Embrace",
        "up" => "BGRampage+",
        "base" => "BGRampage",
        "sentinel" => "BGSentinel",
        "old-a" => "idle",
        "old-b" => "idle",
        "draw" => "idle"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "up", "base", "sentinel"],
          exhaust: ["old-a", "old-b"],
          draw: ["draw"],
          known_top: ["draw"]
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("up", "e"))
    {queued, _} = Choices.resolve(waiting, ["sentinel"])
    assert State.actor!(queued, "e").hp == 17
    assert State.actor!(queued, "p").energy == 0
    assert State.zones!(queued, "p").hand == ["base"]
    assert State.zones!(queued, "p").discard == ["up"]
    assert length(Reactions.available(queued)) == 2

    ready =
      Enum.reduce(Reactions.available(queued), queued, fn id, current ->
        {next, _} = Reactions.resolve(current, id)
        next
      end)

    {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("base", "e"))
    assert State.actor!(done, "e").hp == 14
    assert Enum.find(trace, &(&1.op == :hit)).base_amount == 3
    assert State.actor!(done, "p").energy == 1
  end
end
