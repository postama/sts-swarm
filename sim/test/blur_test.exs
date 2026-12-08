defmodule Spire.BlurTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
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
  alias Spire.Content.BoardGame.Cards.Blur
  @fixtures __DIR__ |> Path.join("fixtures/blur.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "48 Python scenarios compare conditional Block, affordability and capped actual gain" do
    assert length(@fixtures["cases"]) == 48

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          Blur.definitions() ++ [idle()],
          Map.new(example["discarded"], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: example["block"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: example["discarded"] ++ [key]))

      moves =
        Enum.map(example["discarded"], &CardMove.new("p", &1, :hand, :discard, :manual_discard))

      {initial, _} = CardMove.resolve_batch(initial, moves)
      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      next =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          gains = Enum.filter(trace, &(&1.op == :gain_block))
          assert length(gains) == if(moves == [], do: 1, else: 2)

          assert Enum.sum(Enum.map(gains, & &1.block_gained)) ==
                   example["after"]["block"] - example["block"]

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          initial
        end

      assert State.actor!(next, "p").block == example["after"]["block"]
      assert State.actor!(next, "p").energy == example["after"]["energy"]
      assert State.zones!(next, "p").hand == example["after"]["hand"]
      assert State.zones!(next, "p").discard == example["after"]["discard"]
      assert TurnStats.get(next, "p").manual_discards == example["after"]["manual_discards"]
      assert Codec.decode_state(Codec.encode_state(next)) == next
    end

    for c <- Blur.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "a Prepared discard enables the bonus, while reset counters disable it despite the same discard pile" do
    for {key, base} <- [{"BGBlur", 2}, {"BGBlur+", 3}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle()], %{
          "prepared" => "BGPrepared",
          "blur" => key,
          "other" => "idle",
          "draw" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["prepared", "blur", "other"], draw: ["draw"]))

      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("prepared"))
      {ready, _} = Choices.resolve(waiting, ["other"])
      {bonus, _} = CardPlay.play(ready, catalog, "p", Action.play_card("blur"))
      assert State.actor!(bonus, "p").block == base + 1
      reset = Reactions.reset_turn(ready)
      assert State.zones!(reset, "p").discard == State.zones!(ready, "p").discard
      {plain, _} = CardPlay.play(reset, catalog, "p", Action.play_card("blur"))
      assert State.actor!(plain, "p").block == base
    end
  end
end
