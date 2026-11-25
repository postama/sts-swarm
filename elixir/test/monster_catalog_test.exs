defmodule Spire.MonsterCatalogTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Combat, Encounter, EnemyIntent, State, Zones}
  alias Spire.Content.BoardGame.Cards.{Burn, Dazed, Slimed, VoidCard}
  alias Spire.Content.BoardGame.Monsters

  @cases Path.join(__DIR__, "fixtures/monster_catalog.json")
         |> File.read!()
         |> :json.decode()
         |> Map.fetch!("cases")

  @summon_cases Path.join(__DIR__, "fixtures/monster_summons.json")
                |> File.read!()
                |> :json.decode()
                |> Map.fetch!("cases")

  test "the native registry and named replays cover the same unique keys" do
    assert Monsters.definitions() |> Enum.map(& &1.key) |> Enum.sort() ==
             (@cases ++ @summon_cases) |> Enum.map(& &1["key"]) |> Enum.uniq() |> Enum.sort()
  end

  test "Snecko sets the first-card price from the locked intent even after a pass" do
    {state, catalog} = initial(42)
    encounter = Encounter.new("snecko", [{Monsters.fetch!("BGSnecko"), 0}])
    combat = Encounter.combat(encounter, state, catalog, "p", hand_size: 1)
    {first, _} = Combat.start(combat)
    assert first.state.die.face == 5
    assert confusion_stacks(first) == 3

    {second, _} = Combat.step(first, :end_turn)
    assert second.state.die.face == 1
    assert confusion_stacks(second) == 2
  end

  defp confusion_stacks(combat) do
    [{_, %{stacks: stacks}}] = Spire.PowerChange.sources(combat.state, "p")
    stacks
  end

  for %{"key" => key, "seed" => seed, "frames" => [first | subsequent]} <- @summon_cases do
    @tag :monster_replay
    test "#{key} matches the source's summon checkpoints and can continue after worker exchange" do
      key = unquote(key)
      enemy = Monsters.fetch!(key)
      encounter = Encounter.new(key, [{enemy, 0}])
      {state, catalog} = initial(unquote(seed), 1000, 5)
      initial = Encounter.combat(encounter, state, catalog, "p", hand_size: 1)
      {started, _} = initial |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
      started = finish_end_turn(started)
      check_summons(started, unquote(Macro.escape(first)), key)

      Enum.reduce(unquote(Macro.escape(subsequent)), started, fn expected, combat ->
        restored = combat |> Codec.encode_combat() |> Codec.decode_combat()
        assert changed_fields(restored, combat) == []
        assert changed_fields(restored.state, combat.state) == []
        {next, _} = Combat.step(restored, :end_turn)
        next = finish_end_turn(next)
        check_summons(next, expected, key)
        next
      end)
    end
  end

  for {key, cases} <- Enum.group_by(@cases, & &1["key"]) do
    @tag :monster_replay
    test "#{key} uses the normal combat path with Python-coupled rolls" do
      enemy = Monsters.fetch!(unquote(key))
      encounter = Encounter.new("replay", [{enemy, 0}])

      for %{"seed" => seed, "frames" => [first | subsequent]} = replay <-
            unquote(Macro.escape(cases)) do
        {state, catalog} = initial(seed)
        initial = Encounter.combat(encounter, state, catalog, "p", hand_size: 1)
        {started, _} = initial |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
        assert frame(started) == first

        rules_hp =
          Map.get_lazy(replay, "rules_hp", fn -> Enum.map(replay["frames"], & &1["hp"]) end)

        Enum.reduce(Enum.zip(subsequent, tl(rules_hp)), started, fn {expected, hp}, combat ->
          {next, _} = Combat.step(combat, :end_turn)
          next = finish_end_turn(next)
          assert frame(next) == %{expected | "hp" => hp}
          next
        end)
      end
    end
  end

  defp finish_end_turn(combat) do
    case Combat.legal_actions(combat) do
      [{kind, _} = action | _] when kind in [:reaction, :discard] ->
        {next, _} = Combat.step(combat, action)
        finish_end_turn(next)

      _ ->
        combat
    end
  end

  defp changed_fields(left, right) do
    left
    |> Map.from_struct()
    |> Enum.reject(fn {field, value} -> field == :state or Map.fetch!(right, field) == value end)
    |> Enum.map(&elem(&1, 0))
  end

  defp check_summons(combat, expected, key) do
    assert map_size(combat.state.summons) == expected["summons"]
    assert Spire.Summon.living_count(combat.state, "@enemy/0") == expected["living_summons"]
    assert "@enemy/0" in combat.state.escaped == expected["escaped"]
    enemy_hp = if expected["escaped"], do: 0, else: expected["enemy_hp"]
    assert State.actor!(combat.state, "@enemy/0").hp == enemy_hp
    assert State.actor!(combat.state, "p").gold == expected["gold"]
    assert combat.phase in [:won, :lost] == expected["terminal"]

    for {id, summon} <- combat.state.summons do
      assert summon.owner == "@enemy/0"
      assert id in combat.enemy_order
    end

    if String.starts_with?(key, [
         "BGTheCollector",
         "BGReptomancer",
         "BGSnakeDagger",
         "BGExploder",
         "BGTransient",
         "BGBronzeOrb_",
         "BGLooter",
         "BGMugger"
       ]) do
      assert State.actor!(combat.state, "p").hp == Map.get(expected, "rules_hp", expected["hp"])
    end
  end

  defp initial(seed, hp \\ 100, gold \\ 0) do
    cards = [Dazed.base(), Burn.base(), Slimed.base(), VoidCard.base()]

    copies =
      for card <- cards, index <- 1..10, into: %{} do
        {"#{card.key}/#{index}", card.key}
      end

    state =
      State.new(%{"p" => Actor.new(:player, hp, hp, gold: gold)}, seed)
      |> State.put_zones("p", Zones.new(supply: Enum.sort(Map.keys(copies))))

    {state, Catalog.new(cards, copies)}
  end

  defp frame(combat) do
    player = State.actor!(combat.state, "p")
    enemy = State.actor!(combat.state, "@enemy/0")
    zones = State.zones!(combat.state, "p")
    def_keys = &Enum.map(&1, fn copy -> Catalog.card!(combat.catalog, combat.state, copy).key end)

    %{
      "hp" => player.hp,
      "weak" => player.weak,
      "vulnerable" => player.vulnerable,
      "enemy_hp" => enemy.hp,
      "enemy_block" => enemy.block,
      "enemy_strength" => enemy.strength,
      "intent_hits" => EnemyIntent.hit_count(combat.state, "@enemy/0"),
      "face" => combat.state.die.face,
      "hand" => def_keys.(zones.hand),
      "draw_count" => length(zones.draw),
      "discard" => def_keys.(zones.discard),
      "end_turn" => :end_turn in Combat.legal_actions(combat)
    }
  end
end
