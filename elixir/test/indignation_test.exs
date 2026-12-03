defmodule Spire.IndignationTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    EnemyLayout,
    Program,
    Reactions,
    Stance,
    StanceChange,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Indignation
  @fixtures __DIR__ |> Path.join("fixtures/indignation.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  defp actors(energy) do
    Map.new(0..3, &{"e#{&1}", Actor.new(:enemy, 20, 20)})
    |> Map.put("p", Actor.new(:player, 10, 10, energy: energy))
  end

  defp rows(state),
    do:
      state
      |> EnemyLayout.put_row("e2", 1)
      |> EnemyLayout.put_row("e3", 1)
      |> EnemyLayout.put_boss("e3")

  defp verify(state, expected) do
    assert State.stance!(state, "p") == stance(expected["stance"])
    assert State.actor!(state, "p").energy == expected["energy"]
    assert TurnStats.get(state, "p").stance_changes == if(expected["changed"], do: 1, else: 0)

    for i <- 0..3 do
      enemy = State.actor!(state, "e#{i}")
      result = Enum.at(expected["enemies"], i)
      assert {enemy.hp, enemy.vulnerable} == {result["hp"], result["vulnerable"]}
    end

    assert State.zones!(state, "p").hand == expected["hand"]
    assert State.zones!(state, "p").discard == expected["discard"]
    assert state.rng.state == expected["rng_state"]
    assert state.pending_choice != nil == expected["pending"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "180 Python cases and every one of 456 target outcomes compare conditional play and chosen row/Boss behavior" do
    assert length(@fixtures["cases"]) == 180
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["choices"]))) == 456

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Indignation.definitions(), %{example["key"] => example["key"]})

      actors =
        Map.new(0..3, fn i ->
          dead = example["dead"] == i

          {"e#{i}",
           Actor.new(:enemy, if(dead, do: 0, else: 20), 20,
             vulnerable: if(dead, do: 0, else: example["vulnerable"])
           )}
        end)
        |> Map.put("p", Actor.new(:player, 10, 10, energy: example["energy"]))

      initial =
        State.new(actors, example["seed"])
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      initial =
        Enum.reduce(
          0..3,
          initial,
          &EnemyLayout.put_row(&2, "e#{&1}", Enum.at(example["rows"], &1))
        )

      initial =
        if is_integer(example["boss"]),
          do: EnemyLayout.put_boss(initial, "e#{example["boss"]}"),
          else: initial

      action = Action.play_card(example["key"])

      assert CardPlay.legal_actions(initial, catalog, "p") ==
               if(example["played"], do: [action], else: [])

      if example["played"] do
        {after_play, trace} = CardPlay.play(initial, catalog, "p", action)
        verify(after_play, example["after_play"])
        assert Choices.available(after_play) == Enum.map(example["targets"], &"e#{&1}")

        assert CardPlay.preview(initial, catalog, "p", action) ==
                 Choices.result(after_play, trace)

        if example["targets"] != [] do
          assert State.zones!(after_play, "p").playing == [example["key"]]
          restored = Codec.decode_state(Codec.encode_state(after_play))

          for target <- example["choices"] do
            {done, trace} = Choices.resolve(restored, "e#{target["target"]}")
            verify(done, target["after"])
            assert State.zones!(done, "p").playing == []

            assert Choices.preview(restored, "e#{target["target"]}") == %{
                     observation: State.observe(done),
                     trace: trace
                   }
          end
        else
          assert State.zones!(after_play, "p").playing == []
        end
      else
        assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
        verify(initial, example["after_play"])
      end
    end

    for card <- Indignation.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)

      assert Card.mechanics(card).body.condition == %{
               op: :stance_is,
               owner: %{binding: :self},
               stance: :wrath
             }
    end
  end

  test "first copy enters Wrath, second applies Vulnerable, and Flying Sleeves consumes it once across both hits" do
    for card <- Indignation.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "first" => card.key,
          "second" => card.key,
          "sleeves" => "BGFlyingSleeves"
        })

      initial =
        State.new(actors(3))
        |> rows()
        |> State.put_zones("p", Zones.new(hand: ["first", "second", "sleeves"]))

      enemies = ["e0", "e1", "e2", "e3"]

      combat =
        Combat.new(initial, catalog, "p", enemies, Map.new(enemies, &{&1, Program.sequence([])}),
          hand_size: 1
        )

      {combat, _} = Combat.start(combat)
      {wrath, _} = Combat.step(combat, {:play, Action.play_card("first")})
      assert State.stance!(wrath.state, "p") == :wrath
      assert wrath.state.pending_choice == nil
      assert State.actor!(wrath.state, "p").energy == 2
      assert Enum.all?(enemies, &(State.actor!(wrath.state, &1).vulnerable == 0))
      {waiting, _} = Combat.step(wrath, {:play, Action.play_card("second")})
      assert State.zones!(waiting.state, "p").playing == ["second"]
      assert Enum.all?(Combat.legal_actions(waiting), &match?({:choose_enemy, _}, &1))

      {applied, _} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:choose_enemy, "e2"})

      assert State.actor!(applied.state, "e0").vulnerable == 0
      assert State.actor!(applied.state, "e1").vulnerable == 0
      assert State.actor!(applied.state, "e2").vulnerable == 1

      assert State.actor!(applied.state, "e3").vulnerable ==
               if(card.key == "BGIndignation+", do: 1, else: 0)

      {played, trace} = Combat.step(applied, {:play, Action.play_card("sleeves", "e2")})
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [4, 4]
      assert State.actor!(played.state, "e2").hp == 12
      assert State.actor!(played.state, "e2").vulnerable == 0

      assert State.actor!(played.state, "e3").vulnerable ==
               if(card.key == "BGIndignation+", do: 1, else: 0)

      {done, _} = Spire.CombatTestHelper.end_turn_and_resolve(played)
      assert State.actor!(done.state, "p").hp == 9
    end
  end

  test "debuff-triggered Calm entry waits for selection and cleanup and does not run the inactive Wrath branch" do
    for card <- Indignation.definitions(), vulnerable <- [0, 3] do
      catalog = Catalog.new(Indignation.definitions(), %{"copy" => card.key})

      initial =
        State.new(actors(1))
        |> rows()
        |> State.put_stance("p", :wrath)
        |> State.put_actor("e2", Actor.new(:enemy, 20, 20, vulnerable: vulnerable))
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "calm",
          Trigger.new(:debuff_applied, StanceChange.new("p", :calm), actor: "e2")
        )

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert Reactions.available(waiting) == []
      {queued, _} = Choices.resolve(waiting, "e2")
      assert State.stance!(queued, "p") == :wrath
      assert State.zones!(queued, "p").discard == ["copy"]
      assert State.actor!(queued, "p").energy == 0

      if vulnerable == 0 do
        [id] = Reactions.available(queued)
        {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
        assert State.stance!(done, "p") == :calm
        assert State.actor!(done, "p").energy == 0
      else
        assert Reactions.available(queued) == []
      end
    end
  end
end
