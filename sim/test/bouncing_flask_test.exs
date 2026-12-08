defmodule Spire.BouncingFlaskTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    Poison,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.BouncingFlask
  alias Spire.Content.BoardGame.Powers.Distraction
  @fixtures __DIR__ |> Path.join("fixtures/bouncing_flask.json") |> File.read!() |> :json.decode()
  defp initial(example) do
    state =
      State.new(
        %{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
          "e0" => Actor.new(:enemy, 100, 100),
          "e1" => Actor.new(:enemy, if(example["dead"] == 1, do: 0, else: 100), 100)
        },
        example["seed"]
      )

    {state, _} =
      Program.run(
        state,
        Effect.apply_poison("e0", Quantity.literal(:poison, example["existing"]))
      )

    State.put_zones(state, "p", Zones.new(hand: [example["key"]]))
  end

  test "48 Python cases and all 84 successive target paths compare 222 resource checkpoints" do
    assert length(@fixtures["cases"]) == 48
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["paths"]))) == 84

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(BouncingFlask.definitions(), %{key => key})
      state = initial(example)
      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(state, catalog, "p") == example["played"]

      if example["played"] do
        {waiting, trace} = CardPlay.play(state, catalog, "p", action)
        assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
        assert Choices.available(waiting) == Enum.map(example["waiting"]["targets"], &"e#{&1}")

        for path <- example["paths"] do
          Enum.zip(path["targets"], path["checkpoints"])
          |> Enum.with_index(1)
          |> Enum.reduce(waiting, fn {{target, expected}, step}, current ->
            final = step == length(path["targets"])
            assert State.zones!(current, "p").playing == [key]
            assert TurnStats.get(current, "p").cards_played == 0
            assert CardPlay.legal_actions(current, catalog, "p") == []

            {done, trace} =
              Choices.resolve(Codec.decode_state(Codec.encode_state(current)), "e#{target}",
                combat: true
              )

            assert Choices.preview(current, "e#{target}", combat: true) ==
                     Choices.result(done, trace)

            for {enemy, i} <- Enum.with_index(expected["enemies"]) do
              assert {State.actor!(done, "e#{i}").hp, Poison.count(done, "e#{i}")} ==
                       {enemy["hp"], enemy["poison"]}
            end

            assert State.actor!(done, "p").energy == expected["energy"]
            assert done.rng.state == expected["rng_state"]
            assert Choices.available(done) == Enum.map(expected["targets"], &"e#{&1}")
            assert State.zones!(done, "p").discard == if(final, do: expected["discard"], else: [])
            assert TurnStats.get(done, "p").cards_played == if(final, do: 1, else: 0)

            if final do
              assert State.zones!(done, "p").playing == []
              assert State.zones!(done, "p").hand == expected["hand"]
              assert TurnStats.get(done, "p").skills_played == 1
              assert TurnStats.get(done, "p").attacks_played == 0
            end

            done
          end)
        end
      else
        assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
      end
    end

    assert Card.upgraded(BouncingFlask.base()) == BouncingFlask.upgraded()

    for card <- BouncingFlask.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "queued token reactions wait across every choice, and capped later placements still finish the card" do
    key = "BGBouncingFlask+"
    catalog = Catalog.new(BouncingFlask.definitions(), %{key => key})

    for existing <- [0, 29, 30] do
      {state, _} =
        Program.run(
          initial(%{
            "energy" => 2,
            "dead" => nil,
            "existing" => existing,
            "seed" => 42,
            "key" => key
          }),
          PowerChange.new(
            :apply_power,
            "p",
            Distraction.definition(),
            Quantity.literal(:count, 2)
          )
        )

      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card(key))

      done =
        Enum.reduce(["e0", "e1", "e0"], waiting, fn target, current ->
          assert State.actor!(current, "p").block == 0
          assert Reactions.available(current) == []
          {next, _} = Choices.resolve(current, target, combat: true)
          next
        end)

      assert done.pending_choice == nil
      assert State.zones!(done, "p").discard == [key]
      assert Poison.count(done, "e0") == min(30, existing + 2)
      assert Poison.count(done, "e1") == if(existing == 0, do: 1, else: 0)
      assert State.actor!(done, "p").block == 0
      assert done.rng == state.rng

      if existing < 30 do
        [id] = Reactions.available(done)
        {resolved, _} = Reactions.resolve(done, id)
        assert State.actor!(resolved, "p").block == 2
      else
        assert Reactions.available(done) == []
      end
    end
  end
end
