defmodule Spire.DeflectTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    Shivs,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Deflect
  @fixtures __DIR__ |> Path.join("fixtures/deflect.json") |> File.read!() |> :json.decode()

  test "48 Python plays compare the held-token bonus, separate grants and capped Block" do
    assert length(@fixtures["cases"]) == 48
    assert Cards.fetch!("BGDeflect") == Deflect.base()

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])
      catalog = Catalog.new(Deflect.definitions(), %{card.key => card.key})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, block: example["block"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key]))
        |> Shivs.put("p", example["shivs"])

      action = Action.play_card(card.key)
      assert action in CardPlay.legal_actions(state, catalog, "p")
      {done, trace} = CardPlay.play(state, catalog, "p", action)
      expected = example["after"]
      assert State.actor!(done, "p").block == expected["block"]
      assert State.actor!(done, "p").energy == expected["energy"]
      assert Shivs.count(done, "p") == expected["shivs"]
      assert TurnStats.get(done, "p").cards_played == expected["cards"]
      assert TurnStats.get(done, "p").attacks_played == expected["attacks"]
      assert State.zones!(done, "p").hand == expected["hand"]
      assert State.zones!(done, "p").discard == expected["discard"]
      assert done.rng.state == expected["rng_state"]
      gains = Enum.filter(trace, &(&1.op == :gain_block))
      assert length(gains) == if(example["shivs"] > 0, do: 2, else: 1)
      assert Enum.sum(Enum.map(gains, & &1.block_gained)) == expected["block"] - example["block"]

      assert CardPlay.preview(state, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end

    assert Card.upgraded(Deflect.base()) == Deflect.upgraded()
  end

  test "gaining then spending tokens changes future Deflect grants without spending tokens on Deflect" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "dance" => "BGBladeDance",
        "first" => "BGDeflect",
        "second" => "BGDeflect"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["dance", "first", "second"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dance"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("first"))
    assert State.actor!(state, "p").block == 2
    assert Shivs.count(state, "p") == 2

    {state, _} =
      Program.run(state, Program.repeat(Quantity.literal(:count, 2), Shivs.use("p", "e")))

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("second"))
    assert State.actor!(done, "p").block == 3
    assert State.actor!(done, "p").energy == 0
    assert Shivs.count(done, "p") == 0
    assert State.actor!(done, "e").hp == 98
  end

  test "separate actual Block grants create distinct facts while capped zero gains create none" do
    catalog = Catalog.new(Deflect.definitions(), %{"copy" => "BGDeflect"})

    for {block, events} <- [{0, 2}, {19, 1}, {20, 0}] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, block: block),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Shivs.put("p", 1)
        |> Reactions.register(
          "observer",
          Trigger.new(:block_gained, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
        )

      {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert length(queued.reactions.pending) == events

      done =
        Enum.reduce(List.duplicate(:resolve, events), queued, fn _, current ->
          [id] = Reactions.available(current)
          {next, _} = Reactions.resolve(current, id)
          next
        end)

      assert State.actor!(done, "p").energy == events
    end
  end

  test "another player's tokens do not enable Deflect" do
    catalog = Catalog.new(Deflect.definitions(), %{"copy" => "BGDeflect"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> Shivs.put("q", 5)

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
    assert State.actor!(done, "p").block == 1
    assert Shivs.count(done, "q") == 5
  end
end
