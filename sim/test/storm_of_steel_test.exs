defmodule Spire.StormOfSteelTest do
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
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Shivs,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.StormOfSteel
  alias Spire.Content.BoardGame.Powers.Accuracy
  @fixtures __DIR__ |> Path.join("fixtures/storm_of_steel.json") |> File.read!() |> :json.decode()

  defp combat(state, catalog) do
    state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}
    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, phase: :play, turn: 1)
  end

  defp step(combat, action) do
    preview = Combat.preview(combat, action)
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    {done, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(combat)), action)
    expected = %{observation: Combat.observe(done), trace: trace}

    expected =
      if done.state.pending_choice,
        do: Map.put(expected, :status, :requires_choice),
        else: expected

    assert preview == expected
    done
  end

  defp assert_snapshot(combat, expected) do
    state = combat.state
    enemy = State.actor!(state, "e")
    player = State.actor!(state, "p")

    assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"]}

    assert Shivs.count(state, "p") == expected["stored"]
    stats = TurnStats.get(state, "p")

    assert {stats.cards_played, stats.attacks_played, stats.manual_discards} ==
             {expected["cards"], expected["attacks"], expected["manual_discards"]}

    zones = State.zones!(state, "p")
    assert zones.hand == expected["hand"]
    assert zones.discard == expected["discard"]
    assert Enum.sort(zones.retained) == expected["retained"]
    assert zones.playing == []
    assert state.pending_choice == nil
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "72 Python scenarios compare every legal discard subset and 264 settled outcomes" do
    assert length(@fixtures["cases"]) == 72
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["results"]))) == 264

    for example <- @fixtures["cases"] do
      key = example["key"]

      held =
        Enum.map(example["costs"], fn {id, cost} ->
          Card.new(id, Quantity.literal(:energy, cost), :skill, Program.sequence([]))
        end)

      catalog =
        Catalog.new(
          StormOfSteel.definitions() ++ held,
          Map.new([key | example["hand"]], &{&1, &1})
        )

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 1, strength: 2, weak: 1),
            "e" => Actor.new(:enemy, 100, 100, block: 3, vulnerable: 1)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["hand"]], retained: example["hand"])
        )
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

      waiting = step(combat(state, catalog), {:play, Action.play_card(key)})
      selections = if example["hand"] == [], do: [[]], else: Choices.available(waiting.state)
      assert selections == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        selected =
          if example["hand"] == [],
            do: waiting,
            else: step(waiting, {:choose_cards, result["selected"]})

        if result["after_play"]["excess"] > 0 do
          assert selected.state.pending_choice.spec.op == :shiv_overflow

          assert Quantity.evaluate(selected.state.pending_choice.spec.count, selected.state) ==
                   result["after_play"]["excess"]

          assert Shivs.count(selected.state, "p") == 5
          assert State.zones!(selected.state, "p").playing == [key]
          assert TurnStats.get(selected.state, "p").cards_played == 0
        else
          assert_snapshot(selected, result["after_play"])
        end

        done =
          Enum.reduce(result["decisions"], selected, fn decision, current ->
            step(current, {:choose_shiv_overflow, if(decision == "use", do: ["e"], else: [])})
          end)

        assert_snapshot(done, result["settled"])

        assert TurnStats.get(done.state, "p").discard_actions ==
                 if(result["selected"] == [], do: 0, else: 1)
      end
    end
  end

  test "discard abilities wait through overflow and card cleanup; later drawn cards do not increase the gain" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "image" => "BGAfterImage",
        "storm" => "BGStormOfSteel+",
        "reflex" => "BGReflex",
        "other" => "idle",
        "a" => "idle",
        "b" => "idle"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["image", "storm", "reflex", "other"],
          draw: ["a", "b"],
          known_top: ["b", "a"]
        )
      )
      |> Shivs.put("p", 5)

    current = step(combat(state, catalog), {:play, Action.play_card("image")})
    current = step(current, {:play, Action.play_card("storm")})
    current = step(current, {:choose_cards, ["reflex", "other"]})
    assert length(current.state.reactions.pending) == 2
    assert Reactions.available(current.state) == []
    assert Enum.all?(Combat.legal_actions(current), &match?({:choose_shiv_overflow, _}, &1))
    assert State.zones!(current.state, "p").hand == []
    assert State.zones!(current.state, "p").playing == ["storm"]
    current = step(current, {:choose_shiv_overflow, ["e"]})
    current = step(current, {:choose_shiv_overflow, []})
    current = step(current, {:choose_shiv_overflow, []})
    assert State.zones!(current.state, "p").discard == ["reflex", "other", "storm"]
    assert TurnStats.get(current.state, "p").manual_discards == 2
    assert TurnStats.get(current.state, "p").discard_actions == 1
    image = Enum.find(current.state.reactions.pending, &(&1.body.op == :gain_block))
    draw = Enum.find(current.state.reactions.pending, &(&1.body.op == :draw))
    current = step(current, {:reaction, image.id})
    current = step(current, {:reaction, draw.id})
    assert State.actor!(current.state, "p").block == 1
    assert State.actor!(current.state, "e").hp == 99
    assert State.zones!(current.state, "p").hand == ["b", "a"]
    assert Shivs.count(current.state, "p") == 5
    assert current.state.pending_choice == nil
  end

  test "zero selected cards give the upgrade bonus without a discard fact, and both variants require payment" do
    assert Card.upgraded(StormOfSteel.base()) == StormOfSteel.upgraded()
    assert StormOfSteel.upgraded().upgrade == nil

    for {card, bonus} <- [{StormOfSteel.base(), 0}, {StormOfSteel.upgraded(), 1}] do
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

      catalog =
        Catalog.new(StormOfSteel.definitions() ++ [idle], %{"copy" => card.key, "idle" => "idle"})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy", "idle"]))

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      end

      state = State.put_actor(state, "p", Actor.new(:player, 10, 10, energy: 1))
      waiting = step(combat(state, catalog), {:play, Action.play_card("copy")})
      done = step(waiting, {:choose_cards, []})
      assert Shivs.count(done.state, "p") == bonus
      assert State.zones!(done.state, "p").hand == ["idle"]
      assert TurnStats.get(done.state, "p").discard_actions == 0
      assert TurnStats.get(done.state, "p").manual_discards == 0
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end
end
