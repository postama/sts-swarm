defmodule Spire.PerseveranceTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Perseverance
  @fixtures __DIR__ |> Path.join("fixtures/perseverance.json") |> File.read!() |> :json.decode()

  test "48 actual Python plays compare retained bonuses, separate capped grants and cleanup" do
    assert length(@fixtures["cases"]) == 48

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Perseverance.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 3, block: example["block"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [example["key"]],
            retained: if(example["retained"], do: [example["key"]], else: [])
          )
        )

      action = Action.play_card(example["key"])
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").block == example["after"]["block"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.zones!(done, "p").retained == example["after"]["retained"]
      assert done.rng.state == example["after"]["rng_state"]
      gains = Enum.filter(trace, &(&1.op == :gain_block))
      base = if example["key"] == "BGPerseverance", do: 1, else: 2
      assert Enum.map(gains, & &1.amount) == [base] ++ if(example["retained"], do: [2], else: [])

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done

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
      assert length(queued.reactions.pending) == Enum.count(gains, &(&1.block_gained > 0))
    end

    for card <- Perseverance.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Retaining through a full turn activates both grants before Body Slam reads their Block" do
    for {card, block} <- [{Perseverance.base(), 3}, {Perseverance.upgraded(), 4}] do
      catalog = Catalog.new(Cards.definitions(), %{"copy" => card.key, "slam" => "BGBody Slam"})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy", "slam"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {ending, _} = Combat.step(combat, :end_turn)
      {next_turn, _} = Combat.step(ending, {:discard, "slam"})
      assert State.zones!(next_turn.state, "p").retained == ["copy"]

      {blocked, _} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(next_turn)),
          {:play, Action.play_card("copy")}
        )

      assert State.actor!(blocked.state, "p").block == block
      assert State.zones!(blocked.state, "p").retained == []
      {done, trace} = Combat.step(blocked, {:play, Action.play_card("slam", "e")})
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == block
      assert State.actor!(done.state, "e").hp == 100 - block
    end
  end

  test "another copy and a copy returned after play do not inherit retention memory" do
    for {card, base} <- [{Perseverance.base(), 1}, {Perseverance.upgraded(), 2}] do
      catalog =
        Catalog.new(Perseverance.definitions(), %{"kept" => card.key, "fresh" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["kept", "fresh"], retained: ["kept"]))

      {first, _} = CardPlay.play(initial, catalog, "p", Action.play_card("kept"))
      assert State.actor!(first, "p").block == base + 2
      {second, _} = CardPlay.play(first, catalog, "p", Action.play_card("fresh"))
      assert State.actor!(second, "p").block == 2 * base + 2
      {returned, _} = CardMove.resolve(second, CardMove.new("p", "kept", :discard, :hand))
      {done, trace} = CardPlay.play(returned, catalog, "p", Action.play_card("kept"))
      assert Enum.count(trace, &(&1.op == :gain_block)) == 1
      assert State.actor!(done, "p").block == 3 * base + 2
      assert State.actor!(done, "p").energy == 0
    end
  end
end
