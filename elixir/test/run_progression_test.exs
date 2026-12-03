defmodule Spire.RunProgressionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Effect,
    EnemySelection,
    Quantity,
    Run,
    RunItems,
    RunMap,
    State
  }

  alias Spire.RunMap.Room

  for ascension <- [0, 13] do
    @level ascension
    test "a native Ascension #{ascension} run collects the keys and wins through the Heart" do
      maps = %{
        exordium: map([{:campfire, false}, {:treasure, false}, {:elite, true}, {:boss, false}]),
        city: map([{:boss, false}]),
        beyond: map([{:boss, false}])
      }

      encounter_decks = %{
        exordium: %{elite: ["BoardGame:Gremlin Nob"], boss: ["BoardGame:Hexaghost"]},
        city: %{boss: ["BoardGame:Champ"]},
        beyond: %{boss: ["BoardGame:Time Eater", "BoardGame:Donu and Deca"]}
      }

      run =
        Run.board_game(combat_ready_items(), maps, :ironclad,
          act_four_unlocked: true,
          ascension: @level,
          neow: false,
          encounter_decks: encounter_decks
        )

      second = if @level >= 13, do: ["Donu and Deca"], else: []
      expected_bosses = ["Hexaghost", "Champ", "Time Eater"] ++ second ++ ["The Heart"]
      {finished, bosses} = play_to_end(run, [], 300)
      assert Enum.reverse(bosses) == expected_bosses
      assert Run.observe(finished).phase == :won
      assert Run.observe(finished).region == :ending
      assert Run.observe(finished).act_keys == [:emerald, :ruby, :sapphire]
      guardians = if @level >= 11, do: ["act4_guardians"], else: []

      assert Enum.reverse(finished.maps_revealed) ==
               ["act4_rest", "act4_shop"] ++ guardians ++ ["act4_heart"]

      assert finished == Codec.decode_run(Codec.encode_run(finished))
    end
  end

  test "the assigned Boss card is public without exposing other Boss draws" do
    maps = %{
      exordium: map([{:campfire, false}, {:boss, false}]),
      city: map([{:boss, false}])
    }

    assigned = "BoardGame:Hexaghost"

    encounter_decks = %{
      exordium: %{boss: [assigned, "BoardGame:TheGuardian"]},
      city: %{boss: ["BoardGame:Collector"]}
    }

    run =
      Run.new(combat_ready_items(), maps,
        ascension: 10,
        uncertain_future: true,
        encounter_decks: encounter_decks
      )

    other =
      put_in(run.encounter_decks, %{
        exordium: %{boss: [assigned, "BoardGame:SlimeBoss"]},
        city: %{boss: ["BoardGame:Champ"]}
      })

    assert Run.observe(other) == Run.observe(run)

    assert %{key: ^assigned, members: [%{boss: true, definition: definition}]} =
             Run.observe(run).boss

    assert definition ==
             "BGHexaghost_a10"
             |> Spire.Content.BoardGame.Monsters.fetch!()
             |> Spire.EnemyDefinition.mechanics()

    run =
      run
      |> Run.step({:enter_room, "0"})
      |> Run.step(:rest)
      |> Run.step({:enter_room, "1"})
      |> Run.step(:begin_combat)

    assert Run.observe(run).boss.key == assigned
    assert Codec.decode_run(Codec.encode_run(run)) == run
    assert Run.observe(win_combat(run, 60)).boss == nil
  end

  test "Terminal and Insanity change a won combat before moving on" do
    run =
      Run.board_game(combat_ready_items(), %{exordium: map([{:combat, false}])}, :ironclad,
        daily: [:terminal, :insanity],
        encounter_decks: %{exordium: %{combat: ["BGCultist"]}}
      )
      |> Run.step({:enter_room, "0"})
      |> Run.step(:begin_combat)
      |> win_combat(60)

    actor = State.actor!(run.items.state, run.items.owner)
    assert actor.hp == actor.max_hp - 1
    assert :daily_transform in Run.legal_actions(run)

    transformed = Run.step(run, :daily_transform)
    assert transformed == Run.step(run, :daily_transform)
    refute :daily_transform in Run.legal_actions(transformed)
    assert length(transformed.items.deck) == length(run.items.deck)
    assert transformed.items.deck != run.items.deck
  end

  test "lethal Terminal losses prevent rewards, keys and boss progression" do
    potion_deck = Spire.Content.BoardGame.Potions.shuffled_deck(9)
    [offered | rest] = potion_deck
    beast = Spire.Content.BoardGame.Relics.fetch!("BGWhite Beast Statue")
    items = RunItems.equip(combat_ready_items(), beast)
    items = put_in(items.state.potion_deck, potion_deck)

    for {room, encounter} <- [elite: "BoardGame:Gremlin Nob", boss: "BoardGame:Hexaghost"] do
      run =
        Run.new(items, %{exordium: map([{room, room == :elite}])},
          act_four_unlocked: true,
          daily: [:terminal, :insanity],
          encounter_decks: %{exordium: %{room => [encounter]}}
        )

      run = put_in(run.items.state.actors["p"].hp, 1)

      run =
        run
        |> Run.step({:enter_room, "0"})
        |> Run.step(:begin_combat)
        |> win_combat(60)

      seen = Run.observe(run)
      assert seen.phase == :lost
      assert seen.items.state.actors["p"].hp == 0
      assert seen.legal_actions == []
      assert seen.act_keys == []
      assert seen.bosses_defeated == 0
      assert seen.rewards.unrevealed == []
      assert seen.rewards.bonus_potions == []
      assert run.items.state.potion_deck == rest ++ [offered]
      refute run.daily_transform
      assert run == Codec.decode_run(Codec.encode_run(run))
    end
  end

  test "regular Summon pools return to the deck between combats in the same Act" do
    key = "BoardGame:Easy Small Slimes"
    maps = %{exordium: map([{:combat, false}, {:combat, false}])}

    initial =
      Run.new(combat_ready_items(), maps, encounter_decks: %{exordium: %{combat: [key, key]}})

    first = initial |> Run.step({:enter_room, "0"}) |> Run.step(:begin_combat)
    assert map_size(first.enemy_pools) > 0
    won = win_combat(first, 60)
    assert won.enemy_pools == %{}

    next = Enum.reduce(Map.keys(won.rewards.hidden), won, &Run.step(&2, {:skip_reward, &1}))
    {expected, _, _} = Spire.Content.BoardGame.Encounters.prepare(key, 0, %{}, next.rng)
    second = next |> Run.step({:enter_room, "1"}) |> Run.step(:begin_combat)
    {summon, _} = Enum.at(expected.members, 1)
    assert second.combat.enemy_rules["@enemy/1"] == summon.pattern
  end

  test "White Beast's potion remains available while inspecting printed combat rewards" do
    items =
      RunItems.equip(
        combat_ready_items(),
        Spire.Content.BoardGame.Relics.fetch!("BGWhite Beast Statue")
      )

    run =
      Run.board_game(items, %{exordium: map([{:combat, false}])}, :ironclad,
        neow: false,
        encounter_decks: %{exordium: %{combat: ["BoardGame:Jaw Worm (Easy)"]}}
      )
      |> Run.step({:enter_room, "0"})
      |> Run.step(:begin_combat)
      |> win_combat(60)

    assert [_potion] = Run.observe(run).rewards.bonus_potions
    assert :potion in Run.observe(run).rewards.unrevealed

    run = Run.step(run, {:reveal_reward, :potion})
    assert Run.observe(run).rewards.revealed.potion

    for action <- [{:claim_bonus_potion, 0}, {:claim_reward, :potion, :take}] do
      assert Run.preview(run, action).observation == Run.observe(Run.step(run, action))
    end

    assert run == Codec.decode_run(Codec.encode_run(run))
  end

  test "a revealed card reward previews its acquired copy independently of hidden deck order" do
    maps = %{exordium: map([{:combat, false}])}
    encounter_decks = %{exordium: %{combat: ["BGCultist"]}}

    run =
      Run.board_game(combat_ready_items(), maps, :ironclad,
        neow: false,
        encounter_decks: encounter_decks
      )
      |> Run.step({:enter_room, "0"})
      |> Run.step(:begin_combat)
      |> win_combat(60)
      |> Run.step({:reveal_reward, :normal})

    other = update_in(run.items.decks.normal, &Enum.reverse/1)
    assert Run.observe(other) == Run.observe(run)

    action = {:claim_reward, :normal, {:claim_run_reward, 0}}
    preview = Run.preview(run, action)
    assert preview == Run.preview(other, action)
    assert preview.observation == Run.observe(Run.step(run, action))
    assert length(preview.observation.items.deck) == length(run.items.deck) + 1
  end

  test "combat resets the player board before the next Event" do
    encounter_decks = %{exordium: %{combat: ["BGCultist"]}}
    event_decks = %{exordium: ["BGWorldOfGoop"]}
    maps = %{exordium: map([{:combat, false}, {:event, false}])}

    run =
      Run.new(combat_ready_items(), maps,
        encounter_decks: encounter_decks,
        event_decks: event_decks
      )

    run = put_in(run.items.state.actors["p"].block, 5)

    run =
      run
      |> Run.step({:enter_room, "0"})
      |> Run.step(:begin_combat)
      |> win_combat(60)

    assert Run.observe(run).items.state.actors["p"].block == 0

    run =
      run
      |> Run.step({:skip_reward, :normal})
      |> Run.step({:skip_reward, :gold})
      |> Run.step({:enter_room, "1"})
      |> Run.step({:event, "gather_gold"})

    assert %{block: 0, hp: 498, gold: 3} = Run.observe(run).items.state.actors["p"]
  end

  test "Event combat pays its own reward and settles Deadly Events after the reward choice" do
    maps = %{exordium: map([{:event, false}, {:boss, false}])}
    encounter_decks = %{exordium: %{boss: ["BoardGame:Hexaghost"]}}

    run =
      Run.board_game(combat_ready_items(), maps, :ironclad,
        daily: [:deadly_events],
        encounter_decks: encounter_decks,
        event_decks: %{exordium: ["BGMindBloom"]}
      )

    victory =
      run
      |> Run.step({:enter_room, "0"})
      |> Run.step({:event, "war"})
      |> Run.step(:begin_combat)
      |> win_combat(60)

    assert Run.observe(victory).rewards.unrevealed == [:relic]
    assert State.actor!(victory.items.state, "p").hp == 500
    assert Run.observe(victory).bosses_defeated == 0
    assert victory.encounter_decks == run.encounter_decks
    assert Run.observe(victory).boss == Run.observe(run).boss
    refute {:enter_room, "1"} in Run.legal_actions(victory)

    resolved = Run.step(victory, {:skip_reward, :relic})
    assert State.actor!(resolved.items.state, "p").hp == 498
    assert {:enter_room, "1"} in Run.legal_actions(resolved)
    assert Codec.decode_run(Codec.encode_run(resolved)) == resolved
  end

  test "Colosseum Warm Up offers a potion only if the selected encounter grants one" do
    maps = %{exordium: map([{:event, false}, {:campfire, false}])}

    for {encounter, expected} <- [
          {"BGCultist", [:gold]},
          {"BoardGame:Jaw Worm (Easy)", [:gold, :potion]}
        ] do
      run =
        Run.board_game(combat_ready_items(), maps, :ironclad,
          neow: false,
          encounter_decks: %{exordium: %{combat: [encounter]}},
          event_decks: %{exordium: ["BGColosseum"]}
        )
        |> Run.step({:enter_room, "0"})
        |> Run.step({:event, "continue"})
        |> Run.step({:event, "warm_up"})
        |> Run.step(:begin_combat)
        |> win_combat(60)

      assert Run.observe(run).rewards.unrevealed == expected
      assert run.encounter_decks.exordium.combat == [encounter]
    end
  end

  test "Hallway Encounter uses the encounter room's printed and card rewards" do
    maps = %{exordium: map([{:event, false}, {:event, false}])}
    fight = "BoardGame:Jaw Worm (Easy)"

    prepared =
      Run.board_game(combat_ready_items(), maps, :ironclad,
        neow: false,
        encounter_decks: %{exordium: %{combat: [fight]}},
        event_decks: %{exordium: ["BGGolden Shrine", "BGHallwayEncounter"]}
      )
      |> Run.step({:enter_room, "0"})
      |> Run.step({:event, "pray"})
      |> Run.step({:enter_room, "1"})

    assert [%{encounter_kind: :combat, encounter_room: true}] =
             Run.observe(prepared).event.options

    encounter = Run.step(prepared, {:event, "fight"})
    checkpoint = Codec.decode_run(Codec.encode_run(encounter))
    assert checkpoint == encounter

    finished = checkpoint |> Run.step(:begin_combat) |> win_combat(60)
    assert Run.observe(finished).rewards.unrevealed == [:gold, :normal, :potion]
    assert finished.encounter_decks.exordium.combat == [fight]
  end

  defp combat_ready_items do
    area = Effect.damage(EnemySelection.all(), Quantity.literal(:damage, 500))
    card = Card.new("fixture_area", Quantity.literal(:energy, 0), :skill, area)
    ids = Enum.map(1..12, &"c#{&1}")
    catalog = Catalog.new([card], Map.new(ids, &{&1, card.key}))
    RunItems.new(State.new(%{"p" => Actor.new(:player, 500, 500)}), "p", catalog, ids)
  end

  defp map(kinds) do
    rooms =
      Enum.with_index(kinds, fn {kind, burning}, row ->
        %Room{key: Integer.to_string(row), row: row, kind: kind, burning: burning, token: burning}
      end)

    keys = Enum.map(rooms, & &1.key)
    RunMap.new(rooms, Enum.zip(keys, tl(keys)), hd(keys))
  end

  defp play_to_end(%{phase: :won} = run, bosses, _budget), do: {run, bosses}

  defp play_to_end(run, bosses, budget) when budget > 0 do
    action = select_action(Run.legal_actions(run))

    bosses =
      if action == :finish_combat and Run.observe(run).room == :boss do
        assert Run.observe(run).boss.reward ==
                 Spire.EncounterReward.mechanics(run.combat.encounter_reward)

        [run.combat.encounter_reward.key | bosses]
      else
        bosses
      end

    play_to_end(Run.step(run, action), bosses, budget - 1)
  end

  defp play_to_end(run, bosses, 0),
    do: flunk("run exceeded fixture budget: #{inspect({run.phase, bosses})}")

  defp win_combat(%{phase: :combat} = run, budget) when budget > 0,
    do: win_combat(Run.step(run, select_action(Run.legal_actions(run))), budget - 1)

  defp win_combat(run, _budget), do: run

  defp select_action(actions) do
    Enum.find(actions, &(&1 in [:recall, :claim_sapphire, :advance_region])) ||
      Enum.find(actions, &match?({:combat, {:play, _}}, &1)) ||
      Enum.find(actions, &match?({:skip_reward, _}, &1)) ||
      Enum.find(actions, &(&1 in [{:shop, :close_shop}, {:shop, :return_shop_stock}])) ||
      hd(actions)
  end
end
