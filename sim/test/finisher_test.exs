defmodule Spire.FinisherTest do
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
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Finisher
  @fixtures __DIR__ |> Path.join("fixtures/finisher.json") |> File.read!() |> :json.decode()
  defp prior_card,
    do: Card.new("prior", Quantity.literal(:energy, 0), :attack, Program.sequence([]))

  test "96 actual Python sequences agree on prior-Attack counts, grouped damage and token cleanup" do
    for example <- @fixtures["cases"] do
      key = example["key"]

      earlier =
        Enum.map(List.duplicate(:prior, example["prior"]) |> Enum.with_index(), fn {_, i} ->
          "prior-" <> Integer.to_string(i)
        end)

      catalog =
        Catalog.new(
          Finisher.definitions() ++ [prior_card()],
          Map.new(earlier, &{&1, "prior"}) |> Map.put(key, key)
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: earlier ++ [key]))

      initial =
        Enum.reduce(earlier, initial, fn copy, s ->
          {next, _} = CardPlay.play(s, catalog, "p", Action.play_card(copy))
          next
        end)

      initial =
        initial
        |> State.put_actor("p", %{
          State.actor!(initial, "p")
          | strength: example["strength"],
            weak: example["weak"]
        })
        |> State.put_actor("e", %{
          State.actor!(initial, "e")
          | block: example["block"],
            vulnerable: example["vulnerable"]
        })

      action = Action.play_card(key, "e")
      {next, trace} = CardPlay.play(initial, catalog, "p", action)

      assert {State.actor!(next, "e").hp, State.actor!(next, "e").block,
              State.actor!(next, "e").vulnerable} ==
               {example["after_hp"], example["after_block"], example["after_vulnerable"]}

      assert State.actor!(next, "p").weak == example["after_weak"]
      assert State.actor!(next, "p").energy == example["after_energy"]
      assert TurnStats.get(next, "p").attacks_played == example["attacks"]
      assert TurnStats.get(next, "p").cards_played == example["cards"]
      assert TurnStats.get(next, "p").hits_dealt == example["prior"]
      assert State.zones!(next, "p").discard == example["discard"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(next),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(next)) == next
    end
  end

  test "a later Finisher counts the earlier Finisher but never itself" do
    catalog =
      Catalog.new(Finisher.definitions() ++ [prior_card()], %{
        "prior" => "prior",
        "first" => "BGFinisher",
        "second" => "BGFinisher"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["prior", "first", "second"]))

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("prior"))
    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("first", "e"))
    assert State.actor!(one, "e").hp == 9
    {two, _} = CardPlay.play(one, catalog, "p", Action.play_card("second", "e"))
    assert State.actor!(two, "e").hp == 7
    assert TurnStats.get(two, "p").attacks_played == 3

    for c <- Finisher.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end
end
