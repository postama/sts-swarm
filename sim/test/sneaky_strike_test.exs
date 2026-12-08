defmodule Spire.SneakyStrikeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.SneakyStrike
  @fixtures __DIR__ |> Path.join("fixtures/sneaky_strike.json") |> File.read!() |> :json.decode()

  test "24 Python scenarios agree on manual-discard eligibility, affordability, damage and Energy" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      discarded =
        List.duplicate(:card, example["discards"])
        |> Enum.with_index()
        |> Enum.map(fn {_, i} -> "discard-" <> Integer.to_string(i) end)

      catalog =
        Catalog.new(
          SneakyStrike.definitions() ++ [idle],
          Map.new(discarded, &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"], strength: 1, weak: 1),
          "e" => Actor.new(:enemy, 40, 40, block: 1, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: discarded ++ [key]))

      initial =
        Enum.reduce(discarded, initial, fn copy, s ->
          {next, _} =
            CardMove.resolve(s, CardMove.new("p", copy, :hand, :discard, :manual_discard))

          next
        end)

      action = Action.play_card(key, "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      next =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          initial
        end

      assert {State.actor!(next, "p").energy, State.actor!(next, "p").weak} ==
               {example["after_energy"], example["weak"]}

      assert {State.actor!(next, "e").hp, State.actor!(next, "e").block,
              State.actor!(next, "e").vulnerable} ==
               {example["hp"], example["block"], example["vulnerable"]}

      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert TurnStats.get(next, "p").manual_discards == example["discards"]
    end

    for c <- SneakyStrike.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "a lethal hit ends combat before the conditional refund" do
    c = SneakyStrike.base()
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([c, idle], %{"attack" => c.key, "discard" => "idle"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 1, 1)})
      |> State.put_zones("p", Zones.new(hand: ["discard", "attack"]))

    {initial, _} =
      CardMove.resolve(initial, CardMove.new("p", "discard", :hand, :discard, :manual_discard))

    {next, _} = CardPlay.play(initial, catalog, "p", Action.play_card("attack", "e"))
    assert State.outcome(next) == :won
    assert State.actor!(next, "p").energy == 0
  end
end
