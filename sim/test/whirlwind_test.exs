defmodule Spire.WhirlwindTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Whirlwind
  alias Spire.Content.BoardGame.Powers.Envenom
  @fixtures __DIR__ |> Path.join("fixtures/whirlwind.json") |> File.read!() |> :json.decode()

  test "96 Python X plays compare all 288 row outcomes, including zero-hit rows and one shared Boss" do
    assert length(@fixtures["cases"]) == 96
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["choices"]))) == 288

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Whirlwind.definitions(), %{key => key})

      enemies =
        for i <- 0..3,
            into: %{},
            do:
              {"e#{i}",
               Actor.new(:enemy, 100, 100,
                 block: example["block"],
                 vulnerable: example["vulnerable"]
               )}

      state =
        State.new(
          Map.put(
            enemies,
            "p",
            Actor.new(:player, 10, 10,
              energy: example["energy"],
              strength: example["strength"],
              weak: example["weak"]
            )
          ),
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 2)
        |> EnemyLayout.put_boss("e3")

      assert CardPlay.legal_actions(state, catalog, "p") ==
               Enum.map(0..example["energy"], &Action.play_card(key, nil, &1))

      action = Action.play_card(key, nil, example["x_energy"])
      {waiting, trace} = CardPlay.play(state, catalog, "p", action)
      assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
      assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")
      assert State.zones!(waiting, "p").playing == [key]
      assert TurnStats.get(waiting, "p").cards_played == 0

      for result <- example["choices"] do
        target = "e#{result["target"]}"

        {done, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

        assert Choices.preview(waiting, target, combat: true) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        expected = result["after"]

        for {enemy, i} <- Enum.with_index(expected["enemies"]) do
          actual = State.actor!(done, "e#{i}")

          assert {actual.hp, actual.block, actual.vulnerable} ==
                   {enemy["hp"], enemy["block"], enemy["vulnerable"]}
        end

        assert State.actor!(done, "p").weak == expected["weak"]
        assert State.actor!(done, "p").energy == expected["energy"]
        assert State.zones!(done, "p").discard == expected["discard"]
        assert done.rng.state == expected["rng_state"]
        assert TurnStats.get(done, "p").attacks_played == 1
        assert TurnStats.get(done, "p").cards_played == 1
      end
    end

    assert Card.upgraded(Whirlwind.base()) == Whirlwind.upgraded()

    for card <- Whirlwind.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "zero-X base row cleanup affects only its row and Boss, emits no hits and keeps paid X across selection" do
    catalog = Catalog.new(Whirlwind.definitions(), %{"copy" => "BGWhirlwind"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2, weak: 1),
        "a" => Actor.new(:enemy, 100, 100, vulnerable: 1),
        "b" => Actor.new(:enemy, 100, 100, vulnerable: 1),
        "boss" => Actor.new(:enemy, 100, 100, vulnerable: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> EnemyLayout.put_row("b", 1)
      |> EnemyLayout.put_row("boss", 2)
      |> EnemyLayout.put_boss("boss")

    {state, _} =
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", Envenom.definition(), Quantity.literal(:count, 1))
      )

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", nil, 0))
    waiting = State.put_actor(waiting, "p", Actor.new(:player, 10, 10, energy: 6, weak: 1))

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "b", combat: true)

    assert State.actor!(done, "p").weak == 0
    assert State.actor!(done, "p").energy == 6
    assert Enum.map(["a", "b", "boss"], &State.actor!(done, &1).vulnerable) == [1, 0, 0]
    assert Enum.all?(["a", "b", "boss"], &(State.actor!(done, &1).hp == 100))
    refute Enum.any?(trace, &(&1.op == :hit))
    assert Reactions.available(done) == []
    assert done.poison == %{}
    assert TurnStats.get(done, "p").attacks_played == 1
  end

  test "later waves keep the selected row after a member dies and hit the Boss only once per wave" do
    catalog = Catalog.new(Whirlwind.definitions(), %{"copy" => "BGWhirlwind+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "a" => Actor.new(:enemy, 1, 1),
        "b" => Actor.new(:enemy, 100, 100),
        "other" => Actor.new(:enemy, 100, 100),
        "boss" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> EnemyLayout.put_row("other", 1)
      |> EnemyLayout.put_row("boss", 2)
      |> EnemyLayout.put_boss("boss")

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", nil, 2))
    {done, trace} = Choices.resolve(waiting, "a", combat: true)
    assert Enum.count(trace, &(&1.op == :hit and &1.target == "a")) == 1
    assert Enum.count(trace, &(&1.op == :hit and &1.target == "boss")) == 3
    assert State.actor!(done, "b").hp == 97
    assert State.actor!(done, "other").hp == 100
    assert State.actor!(done, "p").energy == 0
    assert State.zones!(done, "p").discard == ["copy"]
  end
end
