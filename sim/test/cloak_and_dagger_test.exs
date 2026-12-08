defmodule Spire.CloakAndDaggerTest do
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
  alias Spire.Content.BoardGame.Cards.CloakAndDagger
  alias Spire.Content.BoardGame.Powers.{Accuracy, TimeWarp}

  @fixtures __DIR__
            |> Path.join("fixtures/cloak_and_dagger.json")
            |> File.read!()
            |> :json.decode()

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
    player = State.actor!(state, "p")
    enemy = State.actor!(state, "e")

    assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy, player.block} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"], expected["player_block"]}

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

  test "96 Python plays compare gains, Block, overflow choices, Accuracy and subsequent use" do
    assert length(@fixtures["cases"]) == 96
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])

      catalog =
        Catalog.new(CloakAndDagger.definitions() ++ [idle], %{
          card.key => card.key,
          "idle" => "idle"
        })

      state =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10, energy: 3, strength: 2, weak: 1, block: example["block"]),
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

      waiting = step(combat(state, catalog), {:play, Action.play_card(card.key)})

      if example["after_play"]["excess"] > 0 do
        assert Shivs.count(waiting.state, "p") == 5

        assert Quantity.evaluate(waiting.state.pending_choice.spec.count, waiting.state) ==
                 example["after_play"]["excess"]

        assert State.actor!(waiting.state, "p").block == example["block"]
        assert example["after_play"]["python_player_block"] == example["block"] + 1
        assert State.zones!(waiting.state, "p").playing == [card.key]
        assert TurnStats.get(waiting.state, "p").cards_played == 0
      else
        assert_snapshot(waiting, example["after_play"])
      end

      settled =
        Enum.reduce(example["decisions"], waiting, fn decision, current ->
          step(current, {:choose_shiv_overflow, if(decision == "use", do: ["e"], else: [])})
        end)

      assert_snapshot(settled, example["settled"])
      assert_snapshot(step(settled, {:use_shiv, "e"}), example["after_use"])
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "both variants cost one Energy and upgrade only the token count; Block stops at twenty" do
    assert Card.upgraded(CloakAndDagger.base()) == CloakAndDagger.upgraded()
    assert CloakAndDagger.upgraded().upgrade == nil

    for {card, tokens} <- [{CloakAndDagger.base(), 1}, {CloakAndDagger.upgraded(), 2}] do
      catalog = Catalog.new(CloakAndDagger.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, block: 19),
          "e" => Actor.new(:enemy, 10, 10)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy") in CardPlay.legal_actions(state, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      end

      state = State.put_actor(state, "p", Actor.new(:player, 10, 10, energy: 1, block: 19))
      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert Shivs.count(done, "p") == tokens
      assert State.actor!(done, "p").block == 20
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").discard == ["copy"]
    end
  end

  test "lethal overflow interrupts later Block but still discards the physical Skill" do
    for card <- CloakAndDagger.definitions() do
      catalog = Catalog.new(CloakAndDagger.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 19),
          "e" => Actor.new(:enemy, 1, 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Shivs.put("p", 5)

      waiting = step(combat(state, catalog), {:play, Action.play_card("copy")})
      assert State.actor!(waiting.state, "p").block == 19
      won = step(waiting, {:choose_shiv_overflow, ["e"]})
      assert won.phase == :won
      assert State.actor!(won.state, "p").block == 19
      assert Shivs.count(won.state, "p") == 0
      assert State.zones!(won.state, "p").discard == ["copy"]
      assert TurnStats.get(won.state, "p").cards_played == 1
      assert TurnStats.get(won.state, "p").attacks_played == 1
    end
  end

  test "the last Time Warp card can finish mixed overflow decisions and then gain its Block" do
    catalog = Catalog.new(CloakAndDagger.definitions(), %{"copy" => "BGCloakAndDagger+"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> Shivs.put("p", 5)

    {state, _} =
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", TimeWarp.definition(), Quantity.literal(:count, 1))
      )

    waiting = step(combat(state, catalog), {:play, Action.play_card("copy")})
    assert waiting.state.powers["p"]["BGTimeWarpPower"].stacks == 0
    first = step(waiting, {:choose_shiv_overflow, ["e"]})
    assert State.actor!(first.state, "p").block == 0
    done = step(first, {:choose_shiv_overflow, []})
    assert State.actor!(done.state, "p").block == 1
    assert State.actor!(done.state, "e").hp == 9
    assert State.zones!(done.state, "p").discard == ["copy"]
    assert Shivs.count(done.state, "p") == 5
    assert TurnStats.get(done.state, "p").cards_played == 1
    assert TurnStats.get(done.state, "p").attacks_played == 1
    assert {:use_shiv, "e"} in Combat.legal_actions(done)
  end
end
