defmodule Spire.EncounterCatalogTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Effect,
    Encounter,
    EnemyLayout,
    PotionInventory,
    Quantity,
    RNG,
    RunItems,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Encounters
  alias Spire.Content.BoardGame.Cards.{Burn, Dazed, Slimed, VoidCard}

  @inventory Path.join(__DIR__, "fixtures/catalog_keys.json")
             |> File.read!()
             |> :json.decode()
  @fixtures Path.join(__DIR__, "fixtures/encounter_catalog.json")
            |> File.read!()
            |> :json.decode()

  test "all 64 encounters and in-range frozen Ascension combinations match the frozen keys and source data" do
    assert Encounters.keys() == @inventory["catalog"]["encounters"]

    combinations =
      for %{"key" => key, "ascension" => level} <- @inventory["generated_encounters"],
          level <= 13,
          do: {key, level}

    assert combinations -- Encounters.generated_combinations() == []

    assert for([key, level, _] <- @fixtures["generated"], level <= 13, do: {key, level}) ==
             combinations

    for {key, expected} <- @fixtures["base"] do
      assert projection(Encounters.fetch!(key)) == expected
    end

    for [key, level, expected] <- @fixtures["generated"], level <= 13 do
      assert projection(Encounters.fetch!(key, level)) == expected
    end

    assert Map.new(Encounters.pools(), fn {key, pool} -> {key, pool.variants} end) ==
             @fixtures["pools"]
  end

  test "normal and elite lineups select the native Ascension variants at each boundary" do
    for {key, base, slot, thresholds} <- [
          {"Gremlin Nob", "BGGremlinNob", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Lagavulin", "BGLagavulin", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Book of Stabbing", "BGBookOfStabbing", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Gremlin Leader", "BGGremlinLeader", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Taskmaster", "BGSlaverBoss", 1, [{1, "_a1"}, {12, "_a12"}]},
          {"Giant Head", "BGGiantHead", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Nemesis", "BGNemesis", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Reptomancer", "BGReptomancer", 0, [{1, "_a1"}, {12, "_a12"}]},
          {"Large Slime", "BGAcidSlime_L", 0, [{7, "_a7"}]},
          {"Maw", "BGMaw", 0, [{7, "_a7"}]}
        ] do
      for level <- 0..13 do
        {_, suffix} = Enum.find(Enum.reverse(thresholds), {0, ""}, fn {at, _} -> level >= at end)
        lineup = Encounters.fetch!("BoardGame:" <> key, level)
        assert {base <> suffix, 0, nil} == Enum.at(lineup.slots, slot)
      end
    end
  end

  test "A7 deals the two City summons and the Beyond summon in their registered lineups" do
    for {region, key, summon} <- [
          {:city, "BoardGame:A7 Shelled Parasite and Fungi Beast", "BGFungiBeast_s2!"},
          {:city, "BoardGame:A7 Spheric Guardian and Sentry A", "BGSentry_D3"},
          {:beyond, "BoardGame:A7 Repulsor and Friends", "BGSphericGuardian"},
          {:beyond, "BoardGame:A7 Exploder and Friends", "BGSpiker_2T"}
        ] do
      {base, _} = Spire.RunEncounterDeck.deal(region, 6, RNG.new(42))
      {hard, _} = Spire.RunEncounterDeck.deal(region, 7, RNG.new(42))
      refute key in base.combat
      assert key in hard.combat

      lineup = Encounters.fetch!(key, 7)
      assert Enum.any?(lineup.slots, &match?({^summon, _, _}, &1))
      {prepared, _, _} = Encounters.prepare(key, 7, %{}, RNG.new(42))

      if key == "BoardGame:A7 Exploder and Friends" do
        keys = Enum.map(prepared.members, fn {member, _} -> member.key end)

        assert Enum.sort(Enum.filter(keys, &String.starts_with?(&1, "BGSpiker"))) == [
                 "BGSpiker_2T",
                 "BGSpiker_T2"
               ]
      end
    end
  end

  test "Deca and Donu count as bosses across rows and Deca attacks before Donu's Strength buff" do
    {state, catalog} = supplied_player()
    {encounter, _, _} = Encounters.prepare("BoardGame:Donu and Deca", 0, %{}, RNG.new(42))

    {ready, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    assert EnemyLayout.members(ready.state, 1) == ["@enemy/0", "@enemy/1"]

    assert Enum.map(Encounters.observe_boss("BoardGame:Donu and Deca", 0).members, & &1.boss) == [
             true,
             true
           ]

    ready = Codec.decode_combat(Codec.encode_combat(ready))
    {next, trace} = Combat.step(ready, :end_turn)
    assert for(%{op: :hit, source: "@enemy/0", amount: amount} <- trace, do: amount) == [3, 3]
    assert State.actor!(next.state, "@enemy/0").strength == 1
  end

  test "all Powers referenced by Python enemy definitions are registered natively" do
    native = Spire.Content.BoardGame.Powers.all()
    assert length(@fixtures["enemy_powers"]) == 31
    for key <- @fixtures["enemy_powers"], do: assert(Map.has_key?(native, key), key)
  end

  test "pool choices carry into the next encounter and materialize native combat" do
    key = "BoardGame:Easy Small Slimes"
    rng = RNG.new(17)
    {draw_order, _} = RNG.shuffle(rng, Encounters.pools()["BGExordium.summonAcidSlime"].variants)
    [first, second | _] = draw_order

    {first_lineup, remaining, next_rng} = Encounters.prepare(key, 0, %{}, rng)
    {second_lineup, _, ^next_rng} = Encounters.prepare(key, 0, remaining, next_rng)

    assert Enum.map(first_lineup.members, fn {enemy, _} -> enemy.key end) == [
             "BGSpikeSlime_S",
             first
           ]

    assert Enum.map(second_lineup.members, fn {enemy, _} -> enemy.key end) == [
             "BGSpikeSlime_S",
             second
           ]

    initial =
      State.new(%{"p" => Actor.new(:player, 20, 20)}, 4)
      |> State.put_zones("p", Zones.new())

    catalog = Catalog.new([], %{})

    combat = Encounter.combat(first_lineup, initial, catalog, "p")
    {combat, _} = Combat.start(combat)
    assert EnemyLayout.members(combat.state, 0) == ["@enemy/0", "@enemy/1"]
    assert :end_turn in Combat.legal_actions(combat)
  end

  test "every frozen lineup starts and takes its first enemy round after worker exchange" do
    variants =
      Enum.map(@inventory["catalog"]["encounters"], &{&1, 0}) ++
        Encounters.generated_combinations()

    assert length(variants) == 372
    {initial, catalog} = supplied_player()

    for {key, ascension} <- variants do
      lineup = Encounters.fetch!(key, ascension)
      {encounter, _, _} = Encounters.prepare(key, ascension, %{}, RNG.new(42))
      first = Encounter.combat(encounter, initial, catalog, "p", hand_size: 1)
      assert first.state.enemy_layout.bosses == Enum.map(lineup.bosses, &"@enemy/#{&1}")
      assert Codec.decode_combat(Codec.encode_combat(first)) == first

      {started, _} = Combat.start(first)
      ready = settle_round(started)
      assert :end_turn in Combat.legal_actions(ready), inspect({key, ascension})

      {finished, _} =
        ready |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.step(:end_turn)

      finished = settle_round(finished)
      assert finished.turn == 2, inspect({key, ascension})
      assert :end_turn in Combat.legal_actions(finished), inspect({key, ascension})
    end
  end

  test "the Awakened One occupies the Boss slot after its two Cultists" do
    assert Encounters.fetch!("BoardGame:Awakened One", 0).bosses == [2]
    assert Encounters.fetch!("BoardGame:Awakened One", 10).bosses == [2]
  end

  test "Shelled Parasite's turn two watcher resolves before the attacking Fungi Beast" do
    {encounter, _, _} =
      Encounters.prepare("BoardGame:A7 Shelled Parasite and Fungi Beast", 7, %{}, RNG.new(0))

    state =
      State.new(%{"p" => Actor.new(:player, 30, 30)}, 0) |> State.put_zones("p", Zones.new())

    {combat, _} =
      encounter |> Encounter.combat(state, Catalog.new([], %{}), "p") |> Combat.start()

    {second, _} = Combat.step(combat, :end_turn)
    assert second.state.die.face == 3
    assert State.actor!(second.state, "p").hp == 25

    {waiting, _} = Combat.step(second, :end_turn)
    assert [{:reaction, reaction}] = Combat.legal_actions(waiting)
    waiting = waiting |> Spire.Codec.encode_combat() |> Spire.Codec.decode_combat()
    {third, _} = Combat.step(waiting, {:reaction, reaction})
    assert %{hp: 19, vulnerable: 0} = State.actor!(third.state, "p")
  end

  test "winning Lagavulin offers its printed Gold and relic with independent claim decisions" do
    relic = Spire.Content.BoardGame.Relics.BloodVial.definition()

    card =
      Card.new(
        "defeat",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.defeat_if_hp_at_most(Target.relative(:target), Quantity.literal(:hp, 100)),
        target: :enemy
      )

    catalog = Catalog.new([card], %{"defeat" => card.key})
    state = State.new(%{"p" => Actor.new(:player, 30, 30, gold: 4)}, 42)
    run = RunItems.new(state, "p", catalog, ["defeat"], decks: %{relic: [relic]})
    {encounter, _, _} = Encounters.prepare("BoardGame:Lagavulin", 0, %{}, RNG.new(42))
    {run, combat} = RunItems.begin_encounter(run, encounter, hand_size: 1)

    run = run |> Codec.encode_run_items() |> Codec.decode_run_items()
    {started, _} = combat |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
    {won, _} = Combat.step(started, {:play, Action.play_card("defeat", "@enemy/0")})
    assert won.phase == :won
    rewards = RunItems.finish_combat(run, won)

    assert RunItems.legal_actions(rewards) == [
             :claim_gold,
             :skip_encounter_gold,
             {:reveal_encounter_reward, :relic},
             {:skip_encounter_reward, :relic}
           ]

    skipped =
      rewards
      |> RunItems.step({:skip_encounter_reward, :relic})
      |> RunItems.step(:skip_encounter_gold)

    assert skipped.decks.relic == [relic]
    assert State.actor!(skipped.state, "p").gold == 4

    choices =
      rewards
      |> Codec.encode_run_items()
      |> Codec.decode_run_items()
      |> RunItems.step({:reveal_encounter_reward, :relic})

    assert choices.pending.cards == [relic]
    assert :claim_gold in RunItems.legal_actions(choices)
    result = choices |> RunItems.step(:claim_gold) |> RunItems.step({:claim_run_reward, 0})
    assert State.actor!(result.state, "p").gold == 6
    assert Map.has_key?(result.relics, relic.key)
    assert result.decks.relic == []

    assert_raise ArgumentError, ~r/active run encounter/, fn ->
      RunItems.finish_combat(result, won)
    end

    for action <- [
          {:reveal_encounter_reward, :relic},
          {:skip_encounter_reward, :relic},
          :skip_encounter_gold
        ] do
      assert Codec.decode_run_item_action(Codec.encode_run_item_action(action)) == action
    end
  end

  test "an escaped Looter still grants the encounter's printed potion reward" do
    potion = Spire.Content.BoardGame.Potions.FirePotion.definition()

    state =
      State.new(%{"p" => Actor.new(:player, 30, 30, gold: 5)}, 42)
      |> PotionInventory.put_deck([potion])

    run = RunItems.new(state, "p", Catalog.new([], %{}), [])
    {encounter, _, _} = Encounters.prepare("BoardGame:Looter", 0, %{}, RNG.new(42))
    {run, combat} = RunItems.begin_encounter(run, encounter)
    {combat, _} = Combat.start(combat)

    won =
      Enum.reduce(1..3, combat, fn _, current ->
        {next, _} = Combat.step(current, :end_turn)
        next
      end)

    assert won.phase == :won
    assert won.state.escaped == ["@enemy/0"]
    rewards = RunItems.finish_combat(run, won)
    assert State.actor!(rewards.state, "p").gold == 3
    assert rewards.state.potion_deck == [potion]
    revealed = RunItems.step(rewards, {:reveal_encounter_reward, :potion})
    assert revealed.state.potion_deck == []
    assert PotionInventory.offers(revealed.state, "p") == [potion]
  end

  test "A10 Boss combat carries the source's reduced Gold without changing the base lineup" do
    {initial, catalog} = supplied_player()
    {encounter, _, _} = Encounters.prepare("BoardGame:TheGuardian", 10, %{}, RNG.new(42))
    assert encounter.reward.gold == 3
    assert Encounter.combat(encounter, initial, catalog, "p").encounter_reward.gold == 2
  end

  defp projection(lineup) do
    %{
      "slots" => Enum.map(lineup.slots, fn {key, row, pool} -> [key, row, pool || :null] end),
      "reward" =>
        lineup.reward
        |> Map.from_struct()
        |> Map.reject(&(&1 == {:card_reward, false}))
        |> Map.new(fn {field, value} -> {Atom.to_string(field), value} end)
    }
  end

  defp supplied_player do
    cards = [Dazed.base(), Burn.base(), Slimed.base(), VoidCard.base()]
    copies = for card <- cards, index <- 1..20, into: %{}, do: {"#{card.key}/#{index}", card.key}

    state = State.new(%{"p" => Actor.new(:player, 1000, 1000)}, 42)
    state = State.put_zones(state, "p", Zones.new(supply: Enum.sort(Map.keys(copies))))
    {state, Catalog.new(cards, copies)}
  end

  defp settle_round(combat) do
    case Combat.legal_actions(combat) do
      [{kind, _} = action | _] when kind in [:reaction, :discard, :face_row] ->
        {next, _} = Combat.step(combat, action)
        settle_round(next)

      _ ->
        combat
    end
  end
end
