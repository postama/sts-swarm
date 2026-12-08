defmodule Spire.ResourceScaledCardBatchTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Event,
    PowerChange,
    Quantity,
    Reactions,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "shared actual Attack fixtures verify resource scaling, payment, hit modifiers and Block grants" do
    for {module, name, count} <- [
          {Cards.HandOfGreed, "hand_of_greed", 384},
          {Cards.Choke, "choke", 576},
          {Cards.ReachHeaven, "reach_heaven", 192},
          {Cards.TalkToTheHand, "talk_to_the_hand", 768}
        ] do
      cases =
        __DIR__
        |> Path.join("fixtures/" <> name <> ".json")
        |> File.read!()
        |> :json.decode()
        |> Map.fetch!("cases")

      assert length(cases) == count

      for example <- cases do
        key = example["key"]
        catalog = Catalog.new(module.definitions(), %{key => key})

        initial =
          State.new(
            %{
              "p" =>
                Actor.new(:player, 10, 10,
                  energy: example["energy"],
                  gold: min(Actor.gold_cap(), Map.get(example, "gold", 0)),
                  miracles: example["miracles"],
                  strength: example["strength"],
                  weak: example["weak"],
                  block: example["block"]
                ),
              "e" =>
                Actor.new(:enemy, 100, 100,
                  weak: example["enemy_weak"],
                  vulnerable: example["vulnerable"],
                  block: example["enemy_block"]
                )
            },
            example["seed"]
          )
          |> State.put_zones("p", Zones.new(hand: [key]))

        {initial, _} =
          Resolver.resolve(
            initial,
            Effect.apply_poison("e", Quantity.literal(:poison, example["poison"]))
          )

        {initial, _} =
          PowerChange.resolve(
            initial,
            PowerChange.new(
              :apply_power,
              "p",
              Powers.Dexterity.definition(),
              Quantity.literal(:count, example["dexterity"])
            )
          )

        action = Action.play_card(key, "e")
        assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

        if example["played"] do
          {done, trace} = CardPlay.play(initial, catalog, "p", action)
          expected = example["after"]

          assert {State.actor!(done, "e").hp, State.actor!(done, "e").block,
                  State.actor!(done, "e").weak, State.actor!(done, "e").vulnerable} ==
                   {expected["hp"], expected["enemy_block"], expected["enemy_weak"],
                    expected["vulnerable"]},
                 inspect(example)

          assert Spire.Poison.count(done, "e") == expected["poison"]

          assert {State.actor!(done, "p").block, State.actor!(done, "p").weak,
                  State.actor!(done, "p").energy, State.actor!(done, "p").miracles} ==
                   {expected["block"], expected["weak"], expected["energy"], expected["miracles"]}

          assert State.actor!(done, "p").gold ==
                   min(Actor.gold_cap(), Map.get(expected, "gold", 0))

          assert State.zones!(done, "p").hand == expected["hand"]
          assert State.zones!(done, "p").discard == expected["discard"]
          assert done.rng.state == expected["rng_state"]

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(done),
                   trace: trace
                 }

          assert Codec.decode_state(Codec.encode_state(done)) == done
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
        end
      end
    end
  end

  test "Dramatic Entrance shared row fixtures cover first/later rounds and Boss membership" do
    assert Spire.RowCardFixture.verify(Cards.DramaticEntrance, "dramatic_entrance") == 288
  end

  test "Wreath of Flame actual chosen-X plays retain raw Python cap-expiry differences" do
    document =
      __DIR__ |> Path.join("fixtures/wreath_of_flame.json") |> File.read!() |> :json.decode()

    assert length(document["cases"]) == 72

    assert Enum.any?(document["cases"], fn c ->
             Enum.any?(c["outcomes"], &(&1["classification"] == "printed_lose_x_cap_correction"))
           end)

    for example <- document["cases"] do
      key = example["key"]
      catalog = Catalog.new(Cards.WreathOfFlame.definitions(), %{key => key})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10, energy: example["energy"], strength: example["strength"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))

      assert Enum.map(CardPlay.legal_actions(initial, catalog, "p"), & &1.x_energy) ==
               Enum.map(example["outcomes"], & &1["x_energy"])

      for expected <- example["outcomes"] do
        action = Action.play_card(key, nil, expected["x_energy"])
        {played, trace} = CardPlay.play(initial, catalog, "p", action)

        assert CardPlay.preview(initial, catalog, "p", action) == %{
                 observation: State.observe(played),
                 trace: trace
               }

        {state, _} =
          Resolver.resolve(
            played,
            Effect.gain_strength("p", Quantity.literal(:strength, example["permanent"]))
          )

        before = expected["before_expiry"]
        assert State.actor!(state, "p").strength == before["strength"]
        assert State.actor!(state, "p").energy == before["energy"]
        assert State.zones!(state, "p").discard == before["discard"]
        assert State.zones!(state, "p").exhaust == before["exhaust"]
        assert state.rng.state == before["rng_state"]
        queued = Reactions.record(state, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

        done =
          Enum.reduce(Reactions.available(queued), queued, fn id, current ->
            elem(Reactions.resolve(current, id), 0)
          end)

        assert State.actor!(done, "p").strength == expected["after_strength"]
        assert done.reactions.one_shots == []
        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end
  end

  test "Talk to the Hand emits separate Block grants, defers Juggernaut and stops on immediate victory" do
    catalog = Catalog.new(Cards.TalkToTheHand.definitions(), %{"c" => "BGTalkToTheHand"})

    for hp <- [1, 100] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, miracles: 3),
          "e" => Actor.new(:enemy, hp, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      {state, _} =
        PowerChange.resolve(
          state,
          PowerChange.new(
            :apply_power,
            "p",
            Powers.Juggernaut.definition(),
            Quantity.literal(:count, 1)
          )
        )

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("c", "e"))
      expected = if hp == 1, do: 0, else: 3
      assert State.actor!(done, "p").block == expected
      assert length(done.reactions.pending) == expected
      assert Enum.count(trace, &(&1.op == :gain_block)) == expected
      assert State.zones!(done, "p").discard == ["c"]
    end
  end

  test "definitions preserve identity-independent mechanics and explicit upgrades" do
    for module <- [
          Cards.Choke,
          Cards.ReachHeaven,
          Cards.TalkToTheHand,
          Cards.DramaticEntrance,
          Cards.WreathOfFlame
        ],
        card <- module.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "Dramatic Entrance loses its bonus after the first full combat round" do
    for card <- Cards.DramaticEntrance.definitions() do
      catalog =
        Catalog.new(Cards.DramaticEntrance.definitions(), %{
          "first" => card.key,
          "second" => card.key
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["first"], draw: ["second"]))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Spire.Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {waiting, _} = Combat.step(combat, {:play, Action.play_card("first")})
      {first, _} = Combat.step(waiting, {:choose_enemy, "e"})

      assert State.actor!(first.state, "e").hp ==
               if(card.key == "BGDramatic Entrance+", do: 95, else: 97)

      {second, _} = Combat.step(first, :end_turn)
      assert second.phase == :play
      assert second.turn == 2
      {waiting, _} = Combat.step(second, {:play, Action.play_card("second")})
      {done, _} = Combat.step(waiting, {:choose_enemy, "e"})
      assert State.actor!(done.state, "e").hp == State.actor!(first.state, "e").hp - 2
      assert State.zones!(done.state, "p").exhaust == ["first", "second"]
    end
  end
end
