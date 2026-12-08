defmodule Spire.ExhumeTest do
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
  alias Spire.Content.BoardGame.Cards.Exhume
  @fixtures __DIR__ |> Path.join("fixtures/exhume.json") |> File.read!() |> :json.decode()
  defp state(zones, energy),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: energy),
        "e" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", zones)

  test "24 Python scenarios agree on affordability, eligible choices, recovery and self-Exhaust" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(example["eligible"] ++ ["idle-hand"], &{&1, "idle"})
        |> Map.merge(Map.new(Exhume.definitions(), &{&1.key, &1.key}))

      catalog = Catalog.new(Exhume.definitions() ++ [idle], copies)

      initial =
        state(
          Zones.new(hand: [key, "idle-hand"], exhaust: example["before_exhaust"]),
          example["energy"]
        )

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == (example["results"] != [])

      if example["results"] != [] do
        {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
        preview = CardPlay.preview(initial, catalog, "p", action)
        assert preview.observation == State.observe(waiting)
        assert preview.trace == trace
        selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
        assert selections == Enum.map(example["results"], & &1["selected"])
        assert Codec.decode_state(Codec.encode_state(waiting)) == waiting

        for result <- example["results"] do
          done =
            if waiting.pending_choice do
              {done, _} = Choices.resolve(waiting, result["selected"])
              done
            else
              waiting
            end

          assert State.zones!(done, "p").hand == result["hand"]
          assert State.zones!(done, "p").exhaust == result["exhaust"]
          assert State.zones!(done, "p").playing == []
          assert State.actor!(done, "p").energy == result["energy"]
        end
      end
    end
  end

  test "recovery finishes before Exhume Exhaust activates Dark Embrace and does not re-exhaust Sentinel" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "embrace" => "BGDark Embrace",
        "exhume" => "BGExhume+",
        "older-exhume" => "BGExhume",
        "sentinel" => "BGSentinel",
        "hidden" => "idle"
      })

    initial =
      state(
        Zones.new(
          hand: ["embrace", "exhume"],
          exhaust: ["older-exhume", "sentinel"],
          draw: ["hidden"]
        ),
        3
      )

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("embrace"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("exhume"))
    assert Choices.available(waiting) == [["sentinel"]]
    assert waiting.reactions.pending == []

    {recovered, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["sentinel"])

    assert State.zones!(recovered, "p").hand == ["sentinel"]
    assert State.zones!(recovered, "p").exhaust == ["older-exhume", "exhume"]
    assert State.actor!(recovered, "p").energy == 1
    [id] = Reactions.available(recovered)
    {drawn, _} = Reactions.resolve(recovered, id)
    assert State.zones!(drawn, "p").hand == ["sentinel", "hidden"]
    assert State.actor!(drawn, "p").energy == 1
  end
end
