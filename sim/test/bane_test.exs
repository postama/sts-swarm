defmodule Spire.BaneTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Poison,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Bane
  @fixtures __DIR__ |> Path.join("fixtures/bane.json") |> File.read!() |> :json.decode()
  defp poison(target, n), do: Effect.apply_poison(target, Quantity.literal(:poison, n))

  test "192 Python plays verify one conditional hit, ordinary modifiers and unchanged surviving Poison" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])
      catalog = Catalog.new(Bane.definitions(), %{card.key => card.key})

      state =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: 1,
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key]))

      {state, _} = Program.run(state, poison("e", example["poison"]))
      action = Action.play_card(card.key, "e")
      {done, trace} = CardPlay.play(state, catalog, "p", action)
      expected = example["after"]
      enemy = State.actor!(done, "e")
      player = State.actor!(done, "p")

      assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy,
              Poison.count(done, "e")} ==
               {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                expected["energy"], expected["poison"]}

      assert Enum.count(trace, &(&1.op == :hit)) == 1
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

    assert Card.upgraded(Bane.base()) == Bane.upgraded()
  end

  test "only the selected target's live Poison enables the bonus, including Poison from an actual card" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "first" => "BGBane",
        "poison" => "BGDeadlyPoison+",
        "second" => "BGBane+"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 100, 100),
        "other" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["first", "poison", "second"]))

    {state, _} = Program.run(state, poison("other", 1))
    {state, trace} = CardPlay.play(state, catalog, "p", Action.play_card("first", "e"))
    assert Enum.find(trace, &(&1.op == :hit)).amount == 2
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("poison", "e"))
    {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("second", "e"))
    assert Enum.find(trace, &(&1.op == :hit)).amount == 5
    assert State.actor!(done, "e").hp == 93
    assert Poison.count(done, "e") == 1
    assert Poison.count(done, "other") == 1
    assert State.actor!(done, "p").energy == 0
  end

  test "a lethal single hit clears Poison and both variants require one Energy" do
    for card <- Bane.definitions() do
      catalog = Catalog.new(Bane.definitions(), %{"copy" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 3, 3)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      end

      state = State.put_actor(state, "p", Actor.new(:player, 10, 10, energy: 1))
      {state, _} = Program.run(state, poison("e", 1))
      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.outcome(done) == :won
      assert Poison.count(done, "e") == 0
      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert State.zones!(done, "p").discard == ["copy"]
      assert TurnStats.get(done, "p").attacks_played == 1
    end
  end
end
