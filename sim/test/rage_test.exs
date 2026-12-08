defmodule Spire.RageTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardFilter,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Rage
  @fixtures __DIR__ |> Path.join("fixtures/rage.json") |> File.read!() |> :json.decode()
  defp idle(key, kind),
    do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

  test "96 Python plays compare filtered counts, costs, Block cap correction, cleanup and previews" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      held =
        Enum.map(example["held"], fn entry ->
          idle(
            entry["copy"],
            Enum.find(CardFilter.kinds(), &(Atom.to_string(&1) == entry["kind"]))
          )
        end)

      catalog =
        Catalog.new(
          Rage.definitions() ++ held,
          Map.new(held, &{&1.key, &1.key}) |> Map.put(example["key"], example["key"])
        )

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 3, block: example["block"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [example["key"] | Enum.map(held, & &1.key)]))

      action = Action.play_card(example["key"])
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").block == example["after"]["block"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      gains = Enum.filter(trace, &(&1.op == :gain_block))
      assert length(gains) == example["attacks"]
      assert Enum.all?(gains, &(&1.amount == 1))

      assert Enum.sum(Enum.map(gains, & &1.block_gained)) ==
               min(example["attacks"], 20 - example["block"])

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done

      # Count each positive gain; attempts at an already-full cap emit no gain facts.
      watched =
        Reactions.register(
          initial,
          "watch",
          Trigger.new(
            :block_gained,
            Effect.gain_energy("p", Quantity.literal(:energy, 1)),
            actor: "p"
          )
        )

      {queued, _} = CardPlay.play(watched, catalog, "p", action)
      assert length(queued.reactions.pending) == min(example["attacks"], 20 - example["block"])
    end

    for card <- Rage.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "playing an Attack reduces a later Rage's count while Body Slam reads all granted Block" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "first" => "BGRage",
        "second" => "BGRage+",
        "twin" => "BGTwin Strike",
        "slam" => "BGBody Slam+"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["first", "second", "twin", "slam"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("first"))
    assert State.actor!(state, "p").block == 2
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("twin", "e"))
    {state, trace} = CardPlay.play(state, catalog, "p", Action.play_card("second"))
    assert Enum.count(trace, &(&1.op == :gain_block)) == 1
    assert State.actor!(state, "p").block == 3
    assert State.actor!(state, "p").energy == 0
    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("slam", "e"))
    assert State.actor!(done, "e").hp == 95
    assert State.actor!(done, "p").block == 3
    assert Reactions.available(done) == []
    assert done.reactions.one_shots == []
  end
end
