defmodule Spire.RiddleWithHolesTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    PowerChange,
    Program,
    Quantity,
    Shivs,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.RiddleWithHoles
  alias Spire.Content.BoardGame.Powers.Accuracy

  @fixtures __DIR__
            |> Path.join("fixtures/riddle_with_holes.json")
            |> File.read!()
            |> :json.decode()

  defp assert_snapshot(combat, expected) do
    state = combat.state
    enemy = State.actor!(state, "e")
    player = State.actor!(state, "p")

    assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"]}

    assert Shivs.count(state, "p") == expected["stored"]
    assert TurnStats.get(state, "p").cards_played == expected["cards"]
    assert TurnStats.get(state, "p").attacks_played == expected["attacks"]
    assert State.zones!(state, "p").hand == expected["hand"]
    assert State.zones!(state, "p").discard == expected["discard"]
    assert State.zones!(state, "p").playing == []
    assert state.rng.state == expected["rng_state"]
    assert state.pending_choice == nil
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  defp step(combat, action) do
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    preview = Combat.preview(combat, action)
    {done, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(combat)), action)
    expected = %{observation: Combat.observe(done), trace: trace}

    expected =
      if done.state.pending_choice,
        do: Map.put(expected, :status, :requires_choice),
        else: expected

    assert preview == expected
    done
  end

  test "96 Python card plays compare both gains, overflow policies, Accuracy and subsequent token use" do
    assert length(@fixtures["cases"]) == 96
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])

      catalog =
        Catalog.new(RiddleWithHoles.definitions() ++ [idle], %{
          card.key => card.key,
          "idle" => "idle"
        })

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 3, strength: 2, weak: 1),
            "e" => Actor.new(:enemy, 100, 100, block: 3, vulnerable: 1)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key, "idle"]))
        |> Shivs.put("p", example["initial"])

      {state, _} =
        Program.run(
          state,
          PowerChange.new(
            :apply_power,
            "p",
            Accuracy.definition(),
            Quantity.literal(:count, example["accuracy"])
          )
        )

      state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1
        )

      waiting = step(combat, {:play, Action.play_card(card.key)})

      if example["after_play"]["excess"] > 0 do
        assert Shivs.count(waiting.state, "p") == 5

        assert Quantity.evaluate(waiting.state.pending_choice.spec.count, waiting.state) ==
                 example["after_play"]["excess"]

        assert State.zones!(waiting.state, "p").playing == [card.key]
        assert TurnStats.get(waiting.state, "p").cards_played == 0
        assert State.actor!(waiting.state, "p").energy == 1
      else
        assert_snapshot(waiting, example["after_play"])
      end

      settled =
        Enum.reduce(example["decisions"], waiting, fn decision, current ->
          step(current, {:choose_shiv_overflow, if(decision == "use", do: ["e"], else: [])})
        end)

      assert_snapshot(settled, example["settled"])
      done = step(settled, {:use_shiv, "e"})
      assert_snapshot(done, example["after_use"])
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "both variants are two-Energy Skills that gain tokens without immediately attacking" do
    assert Card.upgraded(RiddleWithHoles.base()) == RiddleWithHoles.upgraded()
    assert RiddleWithHoles.upgraded().upgrade == nil

    for {card, tokens} <- [{RiddleWithHoles.base(), 4}, {RiddleWithHoles.upgraded(), 5}] do
      catalog = Catalog.new(RiddleWithHoles.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy") in CardPlay.legal_actions(state, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      end

      state = State.put_actor(state, "p", Actor.new(:player, 10, 10, energy: 2))
      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "e").hp == 100
      assert Shivs.count(done, "p") == tokens
      assert State.zones!(done, "p").discard == ["copy"]
      assert TurnStats.get(done, "p").skills_played == 1
      assert TurnStats.get(done, "p").attacks_played == 0
      assert Card.mechanics(card).body.count == %{op: :literal, unit: :count, value: tokens}
    end
  end

  test "lethal overflow cleans up the Skill once and abandons remaining excess decisions" do
    for card <- RiddleWithHoles.definitions() do
      catalog = Catalog.new(RiddleWithHoles.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 1, 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Shivs.put("p", 5)

      state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1
        )

      waiting = step(combat, {:play, Action.play_card("copy")})
      assert State.zones!(waiting.state, "p").playing == ["copy"]
      won = step(waiting, {:choose_shiv_overflow, ["e"]})
      assert won.phase == :won
      assert won.state.pending_choice == nil
      assert Combat.legal_actions(won) == []
      assert State.zones!(won.state, "p").discard == ["copy"]
      assert Shivs.count(won.state, "p") == 0
      assert TurnStats.get(won.state, "p").skills_played == 1
      assert TurnStats.get(won.state, "p").cards_played == 1
      assert TurnStats.get(won.state, "p").attacks_played == 1
    end
  end
end
