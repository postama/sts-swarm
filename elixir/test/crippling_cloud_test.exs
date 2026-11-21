defmodule Spire.CripplingCloudTest do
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
    EnemyLayout,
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
  alias Spire.Content.BoardGame.Cards.CripplingCloud
  alias Spire.Content.BoardGame.Powers.{Distraction, FeelNoPain}

  @fixtures __DIR__
            |> Path.join("fixtures/crippling_cloud.json")
            |> File.read!()
            |> :json.decode()

  defp initial(seed, energy, weak, dead) do
    enemies =
      for i <- 0..3, into: %{} do
        {"e#{i}",
         Actor.new(:enemy, if(i == dead, do: 0, else: 100), 100,
           weak: if(i == dead, do: 0, else: weak)
         )}
      end

    State.new(Map.put(enemies, "p", Actor.new(:player, 10, 10, energy: energy)), seed)
    |> EnemyLayout.put_row("e2", 1)
    |> EnemyLayout.put_row("e3", 2)
    |> EnemyLayout.put_boss("e3")
  end

  defp poison(state, n),
    do: elem(Program.run(state, Effect.apply_poison("e2", Quantity.literal(:poison, n))), 0)

  test "64 Python cases compare affordability and all 96 non-scarce row outcomes with one shared row" do
    assert length(@fixtures["cases"]) == 64
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["choices"]))) == 96

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(CripplingCloud.definitions(), %{key => key})

      state =
        initial(example["seed"], example["energy"], example["weak"], example["dead"])
        |> poison(example["existing"])
        |> State.put_zones("p", Zones.new(hand: [key]))

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(state, catalog, "p") == example["played"]

      if example["played"] do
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

            assert {actual.hp, actual.weak, Poison.count(done, "e#{i}")} ==
                     {enemy["hp"], enemy["weak"], enemy["poison"]}
          end

          assert State.actor!(done, "p").energy == expected["energy"]
          assert State.zones!(done, "p").hand == expected["hand"]
          assert State.zones!(done, "p").exhaust == expected["exhaust"]
          assert State.zones!(done, "p").discard == expected["discard"]
          assert done.rng.state == expected["rng_state"]
          assert TurnStats.get(done, "p").cards_played == 1
          assert TurnStats.get(done, "p").skills_played == 1
          assert TurnStats.get(done, "p").attacks_played == 0
        end
      else
        assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
      end
    end

    for card <- CripplingCloud.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end

    assert Card.upgraded(CripplingCloud.base()) == CripplingCloud.upgraded()
  end

  test "scarce and full Poison preserve subsequent Weak, Exhaust and deferred once-per-turn Block" do
    catalog = Catalog.new(CripplingCloud.definitions(), %{"copy" => "BGCripplingCloud+"})

    for pool <- [29, 30], weak <- [0, 3] do
      state =
        initial(42, 2, weak, nil)
        |> poison(pool)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {state, _} =
        Program.run(
          state,
          Program.sequence([
            PowerChange.new(
              :apply_power,
              "p",
              Distraction.definition(),
              Quantity.literal(:count, 2)
            ),
            PowerChange.new(
              :apply_power,
              "p",
              FeelNoPain.definition(),
              Quantity.literal(:count, 1)
            )
          ])
        )

      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      preview = Choices.preview(waiting, "e0", combat: true)

      if pool == 29 do
        assert preview.status == :requires_chance
        assert preview.observation.zones["p"].playing == ["copy"]
        assert preview.observation.zones["p"].exhaust == []
        assert preview.blocked_effect.pool_remaining == 1
      end

      {queued, trace} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e0", combat: true)

      assert State.zones!(queued, "p").exhaust == ["copy"]
      assert queued.pending_choice == nil
      assert Poison.remaining(queued) == 0
      assert Poison.count(queued, "e2") == pool

      assert Enum.map(["e0", "e1", "e3"], &State.actor!(queued, &1).weak) ==
               List.duplicate(min(3, weak + 1), 3)

      assert State.actor!(queued, "e2").weak == weak
      assert State.actor!(queued, "p").block == 0
      resource_ops = Enum.filter(trace, &(&1.op in [:apply_poison, :apply_weak]))

      assert Enum.map(resource_ops, & &1.op) ==
               List.duplicate(:apply_poison, 3) ++ List.duplicate(:apply_weak, 3)

      assert Enum.map(Enum.take(resource_ops, 3), & &1.target) |> Enum.sort() == [
               "e0",
               "e1",
               "e3"
             ]

      assert Enum.map(Enum.drop(resource_ops, 3), & &1.target) == ["e0", "e1", "e3"]
      assert List.last(trace).op == :card_cleanup
      expected_block = if pool == 29 or weak == 0, do: 3, else: 1
      assert length(queued.reactions.pending) == if(expected_block == 3, do: 2, else: 1)

      done =
        Enum.reduce(1..length(queued.reactions.pending), queued, fn _, current ->
          [id | _] = Reactions.available(current)
          {next, _} = Reactions.resolve(current, id)
          next
        end)

      assert State.actor!(done, "p").block == expected_block
      if pool == 30, do: assert(preview == %{observation: State.observe(queued), trace: trace})
    end
  end
end
