defmodule Spire.ConcludeTest do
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
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Conclude
  alias Spire.Content.BoardGame.Powers.SimmeringFury
  @fixtures __DIR__ |> Path.join("fixtures/conclude.json") |> File.read!() |> :json.decode()

  defp snapshot(state, expected) do
    for {result, i} <- Enum.with_index(expected["enemies"]) do
      actor = State.actor!(state, "e#{i}")

      assert {actor.hp, actor.block, actor.vulnerable} ==
               {result["hp"], result["block"], result["vulnerable"]}
    end

    assert State.actor!(state, "p").energy == expected["energy"]
    assert State.actor!(state, "p").weak == expected["weak"]
    assert State.zones!(state, "p").hand == expected["hand"]
    assert State.zones!(state, "p").discard == expected["discard"]

    assert (get_in(state.powers, ["p", "BGConclusionPower", :stacks]) || 0) ==
             expected["conclusion"]

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "192 Python cases compare every row/Boss selection, multi-hit modifier and lock" do
    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Conclude.definitions(), %{key => key})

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

      initial =
        State.new(actors, example["seed"])
        |> State.put_zones("p", Zones.new(hand: [key]))
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      if example["played"] do
        {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
        preview = CardPlay.preview(initial, catalog, "p", action)
        assert preview.observation == State.observe(waiting)
        assert preview.trace == trace
        # Both implementations keep the resolving card outside hand/discard during the choice.
        assert State.actor!(waiting, "p").energy == example["energy"] - 1
        assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")
        assert State.zones!(waiting, "p").playing == [key]
        assert get_in(waiting.powers, ["p", "BGConclusionPower"]) == nil

        for result <- example["choices"] do
          preview = Choices.preview(waiting, "e#{result["target"]}", combat: true)

          {done, trace} =
            Choices.resolve(
              Codec.decode_state(Codec.encode_state(waiting)),
              "e#{result["target"]}",
              combat: true
            )

          assert preview == %{observation: State.observe(done), trace: trace}
          snapshot(done, result["after"])
          assert CardPlay.legal_actions(done, catalog, "p") == []
          assert TurnStats.get(done, "p").attacks_played == 1
        end
      end
    end

    for card <- Conclude.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.kind == :attack
      assert card.character == :watcher
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "lethal row members stop taking hits without retargeting; Boss is hit once per wave with shared Wrath bonuses" do
    actors = %{
      "p" => Actor.new(:player, 10, 10, energy: 1, strength: 2, weak: 1),
      "a" => Actor.new(:enemy, 1, 40, vulnerable: 1),
      "b" => Actor.new(:enemy, 40, 40, vulnerable: 1),
      "boss" => Actor.new(:enemy, 40, 40, vulnerable: 1),
      "other" => Actor.new(:enemy, 40, 40, vulnerable: 1)
    }

    initial =
      State.new(actors, 42)
      |> State.put_zones("p", Zones.new(hand: ["c"]))
      |> State.put_stance("p", :wrath)
      |> EnemyLayout.put_row("boss", 1)
      |> EnemyLayout.put_row("other", 1)
      |> EnemyLayout.put_boss("boss")

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          SimmeringFury.definition(),
          Quantity.literal(:count, 1)
        )
      )

    catalog = Catalog.new(Conclude.definitions(), %{"c" => "BGConclude+"})
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("c"))
    {done, trace} = Choices.resolve(waiting, "a", combat: true)
    assert State.actor!(done, "a").hp == 0
    assert State.actor!(done, "b").hp == 25
    assert State.actor!(done, "boss").hp == 25
    assert State.actor!(done, "other").hp == 40
    assert State.actor!(done, "other").vulnerable == 1
    assert State.actor!(done, "b").vulnerable == 0
    assert State.actor!(done, "p").weak == 0
    assert TurnStats.get(done, "p").hits_dealt == 7
    assert get_in(done.powers, ["p", "BGConclusionPower", :stacks]) == 1

    last_hit =
      trace
      |> Enum.with_index()
      |> Enum.filter(fn {entry, _} -> entry.op == :hit end)
      |> List.last()
      |> elem(1)

    assert Enum.find_index(trace, &match?(%{op: :apply_power}, &1)) > last_hit
  end

  test "immediate victory interrupts remaining printed restriction but still cleans up Conclude" do
    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 10)})
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    catalog = Catalog.new(Conclude.definitions(), %{"c" => "BGConclude+"})
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("c"))
    {won, trace} = Choices.resolve(waiting, "e", combat: true)
    assert State.outcome(won) == :won
    assert State.zones!(won, "p").discard == ["c"]
    assert State.zones!(won, "p").playing == []
    assert Map.get(won.powers, "p", %{}) == %{}
    assert TurnStats.get(won, "p").hits_dealt == 1
    refute Enum.any?(trace, &match?(%{op: :apply_power}, &1))
  end
end
