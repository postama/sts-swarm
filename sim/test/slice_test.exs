defmodule Spire.SliceTest do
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
    Shivs,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Slice
  @fixtures __DIR__ |> Path.join("fixtures/slice.json") |> File.read!() |> :json.decode()

  test "192 Python plays compare live token eligibility and ordinary hit modifiers without spending Shivs" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])
      catalog = Catalog.new(Slice.definitions(), %{card.key => card.key})

      state =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10, strength: example["strength"], weak: example["weak"]),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key]))
        |> Shivs.put("p", example["shivs"])

      action = Action.play_card(card.key, "e")
      assert action in CardPlay.legal_actions(state, catalog, "p")
      {done, trace} = CardPlay.play(state, catalog, "p", action)
      expected = example["after"]
      enemy = State.actor!(done, "e")
      player = State.actor!(done, "p")

      assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
               {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                expected["energy"]}

      assert Shivs.count(done, "p") == expected["shivs"]
      assert TurnStats.get(done, "p").cards_played == expected["cards"]
      assert TurnStats.get(done, "p").attacks_played == expected["attacks"]
      assert State.zones!(done, "p").hand == expected["hand"]
      assert State.zones!(done, "p").discard == expected["discard"]
      assert done.rng.state == expected["rng_state"]

      assert CardPlay.preview(state, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "Blade Dance enables the bonus and spending the last token removes it; Accuracy affects only token hits" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "accuracy" => "BGAccuracy+",
        "dance" => "BGBladeDance",
        "first" => "BGSlice",
        "second" => "BGSlice"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["accuracy", "dance", "first", "second"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("accuracy"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dance"))
    {state, first_trace} = CardPlay.play(state, catalog, "p", Action.play_card("first", "e"))
    assert Enum.find(first_trace, &(&1.op == :hit)).amount == 2
    assert Shivs.count(state, "p") == 2

    {state, _} =
      Program.run(state, Program.repeat(Quantity.literal(:count, 2), Shivs.use("p", "e")))

    assert Shivs.count(state, "p") == 0

    {done, trace} =
      CardPlay.play(
        Codec.decode_state(Codec.encode_state(state)),
        catalog,
        "p",
        Action.play_card("second", "e")
      )

    assert Enum.find(trace, &(&1.op == :hit)).amount == 1
    assert State.actor!(done, "e").hp == 93
    assert State.actor!(done, "p").energy == 0
    assert TurnStats.get(done, "p").cards_played == 4
    assert TurnStats.get(done, "p").attacks_played == 4

    assert CardPlay.preview(state, catalog, "p", Action.play_card("second", "e")) == %{
             observation: State.observe(done),
             trace: trace
           }
  end

  test "only the owner's pool controls the bonus and the upgrade preserves a numeric conditional tree" do
    assert Card.upgraded(Slice.base()) == Slice.upgraded()
    assert Slice.upgraded().upgrade == nil

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 10, 10)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> Shivs.put("q", 5)

    catalog = Catalog.new(Slice.definitions(), %{"copy" => "BGSlice"})
    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
    assert State.actor!(done, "e").hp == 9
    assert Shivs.count(done, "q") == 5
    [amount] = Card.mechanics(Slice.upgraded()).body.amounts
    assert amount.op == :add
    assert amount.unit == :damage
    assert amount.right.op == :conditional
    assert hd(amount.right.condition.arguments).resource == :shivs
  end
end
