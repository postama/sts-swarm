defmodule Spire.SeeingRedTest do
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
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SeeingRed
  @fixtures __DIR__ |> Path.join("fixtures/seeing_red.json") |> File.read!() |> :json.decode()

  test "eight Python scenarios verify payment before reward, Energy cap and physical Exhaust" do
    assert length(@fixtures["cases"]) == 8

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(SeeingRed.definitions(), %{key => key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: [key]))

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(state, catalog, "p") == example["played"]

      next =
        if example["played"] do
          {next, trace} = CardPlay.play(state, catalog, "p", action)

          assert CardPlay.preview(state, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          assert Enum.map(trace, & &1.op) == [
                   :spend_energy,
                   :card_started,
                   :card_body_started,
                   :gain_energy,
                   :card_cleanup
                 ]

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
          state
        end

      assert State.actor!(next, "p").energy == example["after_energy"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").exhaust == example["exhaust"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert Codec.decode_state(Codec.encode_state(next)) == next
    end

    for card <- SeeingRed.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "the free upgrade grants Energy before Dark Embrace draws its Exhaust-triggered card" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "dark" => "BGDark Embrace",
        "red" => "BGSeeing Red+",
        "draw" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(hand: ["dark", "red"], draw: ["draw"], known_top: ["draw"])
      )

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dark"))
    assert State.actor!(initial, "p").energy == 0
    {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("red"))
    assert State.actor!(queued, "p").energy == 2
    assert State.zones!(queued, "p").exhaust == ["red"]
    assert State.zones!(queued, "p").hand == []

    assert CardPlay.preview(initial, catalog, "p", Action.play_card("red")) == %{
             observation: State.observe(queued),
             trace: trace
           }

    [id] = Reactions.available(queued)
    {next, _} = Reactions.resolve(queued, id)
    assert State.zones!(next, "p").hand == ["draw"]
    assert State.actor!(next, "p").energy == 2
  end
end
