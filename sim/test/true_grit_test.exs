defmodule Spire.TrueGritTest do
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
  alias Spire.Content.BoardGame.Cards.TrueGrit
  @fixtures __DIR__ |> Path.join("fixtures/true_grit.json") |> File.read!() |> :json.decode()

  test "36 base/upgrade scenarios match Python choices and resources with the documented Block cap" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          TrueGrit.definitions() ++ [idle],
          Map.put(Map.new(example["hand"], &{&1, "idle"}), key, key)
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: example["block"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: [key | example["hand"]]))

      actions = CardPlay.legal_actions(initial, catalog, "p") |> Enum.filter(&(&1.copy == key))
      assert actions != [] == (example["results"] != [])

      if actions != [] do
        {waiting, trace} = CardPlay.play(initial, catalog, "p", Action.play_card(key))
        preview = CardPlay.preview(initial, catalog, "p", Action.play_card(key))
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
          assert State.zones!(done, "p").discard == result["discard"]
          assert State.zones!(done, "p").exhaust == result["exhaust"]
          assert State.actor!(done, "p").energy == result["energy"]
          assert State.actor!(done, "p").block == result["block"]
        end
      end

      card = Cards.fetch!(key)
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "True Grit exhausting Sentinel under Dark Embrace grants Energy and draws after cleanup" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "embrace" => "BGDark Embrace",
        "grit" => "BGTrue Grit",
        "sentinel" => "BGSentinel"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["embrace", "grit", "sentinel"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("embrace"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("grit"))
    assert Choices.available(waiting) == [["sentinel"]]
    assert State.actor!(waiting, "p").energy == 0
    {state, _} = Choices.resolve(waiting, ["sentinel"])
    assert State.zones!(state, "p").discard == ["grit"]
    assert State.zones!(state, "p").exhaust == ["sentinel"]
    assert length(Reactions.available(state)) == 2
    energy = Enum.find(state.reactions.pending, &(&1.body.op == :gain_energy))
    draw = Enum.find(state.reactions.pending, &(&1.body.op == :draw))
    {state, _} = Reactions.resolve(state, energy.id)
    assert State.actor!(state, "p").energy == 2
    {state, _} = Reactions.resolve(state, draw.id)
    assert State.zones!(state, "p").hand == ["grit"]
    assert State.zones!(state, "p").powers == ["embrace"]
    assert State.actor!(state, "p").block == 1
  end
end
