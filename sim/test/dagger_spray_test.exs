defmodule Spire.DaggerSprayTest do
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
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.DaggerSpray
  @fixtures __DIR__ |> Path.join("fixtures/dagger_spray.json") |> File.read!() |> :json.decode()

  test "192 Python cases compare every row/Boss choice, grouped hits, statuses and affordability" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(DaggerSpray.definitions(), %{key => key})

      actors =
        Map.new(
          0..3,
          &{"e#{&1}",
           Actor.new(:enemy, 100, 100, block: example["block"], vulnerable: example["vulnerable"])}
        )
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: example["energy"],
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      state =
        State.new(actors, example["seed"])
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [key]))
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(state, catalog, "p") == example["played"]

      if example["played"] do
        {waiting, trace} = CardPlay.play(state, catalog, "p", action)
        assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
        assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")
        assert State.zones!(waiting, "p").playing == [key]

        for result <- example["choices"] do
          {done, trace} =
            Choices.resolve(
              Codec.decode_state(Codec.encode_state(waiting)),
              "e#{result["target"]}",
              combat: true
            )

          assert Choices.preview(waiting, "e#{result["target"]}", combat: true) == %{
                   observation: State.observe(done),
                   trace: trace
                 }

          expected = result["after"]

          for {enemy, i} <- Enum.with_index(expected["enemies"]) do
            actual = State.actor!(done, "e#{i}")

            assert {actual.hp, actual.block, actual.vulnerable} ==
                     {enemy["hp"], enemy["block"], enemy["vulnerable"]}
          end

          assert State.actor!(done, "p").energy == expected["energy"]
          assert State.actor!(done, "p").weak == expected["weak"]
          assert State.zones!(done, "p").hand == expected["hand"]
          assert State.zones!(done, "p").discard == expected["discard"]
          assert done.rng.state == expected["rng_state"]
          assert done.powers == %{}
          assert TurnStats.get(done, "p").attacks_played == 1
          assert TurnStats.get(done, "p").cards_played == 1
          assert Codec.decode_state(Codec.encode_state(done)) == done
        end
      else
        assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
      end
    end

    for card <- DaggerSpray.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end

    assert Card.upgraded(DaggerSpray.base()) == DaggerSpray.upgraded()
  end

  test "defeated row members do not redirect later hits and the Boss is hit once per wave" do
    catalog = Catalog.new(DaggerSpray.definitions(), %{"copy" => "BGDaggerSpray+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1, weak: 1, strength: 1),
        "a" => Actor.new(:enemy, 1, 1, vulnerable: 1),
        "b" => Actor.new(:enemy, 10, 10, vulnerable: 1),
        "c" => Actor.new(:enemy, 10, 10, vulnerable: 1),
        "boss" => Actor.new(:enemy, 20, 20, vulnerable: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> EnemyLayout.put_row("c", 1)
      |> EnemyLayout.put_row("boss", 1)
      |> EnemyLayout.put_boss("boss")

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
    {done, trace} = Choices.resolve(waiting, "a", combat: true)
    assert State.actor!(done, "a").hp == 0
    assert State.actor!(done, "b").hp == 4
    assert State.actor!(done, "boss").hp == 14
    assert State.actor!(done, "c").hp == 10
    assert State.actor!(done, "c").vulnerable == 1
    assert State.actor!(done, "p").weak == 0
    assert State.actor!(done, "b").vulnerable == 0
    assert State.actor!(done, "boss").vulnerable == 0
    assert Enum.count(trace, &(&1.op == :hit and &1.target == "a")) == 1
    assert Enum.count(trace, &(&1.op == :hit and &1.target == "boss")) == 3
    assert State.zones!(done, "p").discard == ["copy"]
  end
end
