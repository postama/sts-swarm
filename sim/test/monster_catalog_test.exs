defmodule Spire.MonsterCatalogTest do
  use ExUnit.Case, async: true

  alias Spire.{Action, Actor, Catalog, Codec, Combat, Encounter, EnemyIntent, State, Zones}
  alias Spire.Content.BoardGame.Cards.{Bludgeon, Burn, Dazed, Slimed, StrikeRed, VoidCard}
  alias Spire.Content.BoardGame.{Encounters, Monsters}
  alias Spire.{EnemyPattern, Program}

  @retired_monster "BGSlaverBoss_a2"

  @cases Path.join(__DIR__, "fixtures/monster_catalog.json")
         |> File.read!()
         |> :json.decode()
         |> Map.fetch!("cases")
         |> Enum.reject(&(&1["key"] == @retired_monster))

  @summon_cases Path.join(__DIR__, "fixtures/monster_summons.json")
                |> File.read!()
                |> :json.decode()
                |> Map.fetch!("cases")

  @facing_cases Path.join(__DIR__, "fixtures/monster_facing.json")
                |> File.read!()
                |> :json.decode()
                |> Map.fetch!("cases")

  @frozen_monsters Path.join(__DIR__, "fixtures/catalog_keys.json")
                   |> File.read!()
                   |> :json.decode()
                   |> get_in(["catalog", "monsters"])
                   |> List.delete(@retired_monster)

  test "the native registry and named replays cover the same unique keys" do
    names = Enum.map(@cases ++ @summon_cases, & &1["key"])
    names = names ++ Enum.flat_map(@facing_cases, & &1["enemies"])

    assert @frozen_monsters == Enum.sort(Enum.uniq(names))
    assert @frozen_monsters == Monsters.definitions() |> Enum.map(& &1.key) |> Enum.sort()
  end

  for {key, cases} <- Enum.group_by(@facing_cases, & &1["key"]) do
    test "#{key} matches the source Facing choices and enemy actions" do
      for %{"seed" => seed, "turns" => turns} <- unquote(Macro.escape(cases)) do
        {state, catalog} = initial(seed)
        {encounter, _, _} = Encounters.prepare(unquote(key), 0, %{}, Spire.RNG.new(seed))

        {combat, _} =
          encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

        Enum.reduce(turns, combat, fn turn, current ->
          assert Combat.legal_actions(current) == Enum.map(turn["choices"], &{:face_row, &1})
          assert facing_frame(current) == turn["before"]
          restored = current |> Codec.encode_combat() |> Codec.decode_combat()
          {faced, _} = Combat.step(restored, {:face_row, turn["row"]})
          assert faced.state.enemy_layout.player_rows["p"] == turn["row"]
          assert facing_frame(faced) == turn["after"]
          end_round(faced)
        end)
      end
    end
  end

  test "Blue Slaver deals two damage and adds one Dazed on faces 5 and 6" do
    {encounter, _, _} = Encounters.prepare("BoardGame:Blue Slaver", 0, %{}, Spire.RNG.new(0))

    for {seed, face} <- [{42, 5}, {0, 6}] do
      {state, catalog} = initial(seed)

      {combat, _} =
        encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

      assert combat.state.die.face == face
      assert %{"hp" => 98, "hand" => ["BGDazed"]} = frame(end_round(combat))
    end
  end

  test "Fungi Beasts starts with a six-HP encounter monster and a five-HP summon variant" do
    {state, catalog} = initial(0)
    {encounter, _, _} = Encounters.prepare("BoardGame:Fungi Beasts", 0, %{}, Spire.RNG.new(0))
    {combat, _} = encounter |> Encounter.combat(state, catalog, "p") |> Combat.start()

    assert %{hp: 6, max_hp: 6} = State.actor!(combat.state, "@enemy/0")
    assert %{hp: 5, max_hp: 5} = State.actor!(combat.state, "@enemy/1")
  end

  test "Angry Gremlin Team starts with a four-HP leader and can summon a five-HP Mad Gremlin" do
    {state, catalog} = initial(0)

    {encounter, _, _} =
      Encounters.prepare("BoardGame:Angry Gremlin Team", 0, %{}, Spire.RNG.new(0))

    {combat, _} = encounter |> Encounter.combat(state, catalog, "p") |> Combat.start()

    assert %{hp: 4, max_hp: 4} = State.actor!(combat.state, "@enemy/0")

    assert [summon] =
             for({id, %{definition: %{key: "BGGremlinAngry"}}} <- combat.state.summons, do: id)

    assert %{hp: 5, max_hp: 5} = State.actor!(combat.state, summon)
  end

  test "Red Slaver in the left slot attacks after its ally on faces 3 and 4" do
    encounter =
      Encounter.new("slaver pair", [
        {Monsters.fetch!("BGRedSlaver"), 0},
        {Monsters.fetch!("BGSlaverBoss"), 0}
      ])

    for {seed, face} <- [{4, 3}, {1, 4}] do
      {state, catalog} = initial(seed)
      {combat, _} = encounter |> Encounter.combat(state, catalog, "p") |> Combat.start()
      assert combat.state.die.face == face

      {next, trace} = Combat.step(combat, :end_turn)

      assert [
               %{op: :hit, source: "@enemy/1", amount: 1},
               %{op: :hit, source: "@enemy/0", amount: 2},
               %{op: :apply_vulnerable, target: "p", change: 1}
             ] = Enum.filter(trace, &(&1.op in [:hit, :apply_vulnerable]))

      assert %{hp: 97, vulnerable: 1} = State.actor!(next.state, "p")
    end
  end

  test "Red Slaver hits before adding Dazed on its 1–2 move" do
    {encounter, _, _} = Encounters.prepare("BoardGame:Red Slaver", 0, %{}, Spire.RNG.new(0))
    {state, catalog} = initial(3)

    {combat, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    assert combat.state.die.face == 1
    {next, trace} = Combat.step(combat, :end_turn)

    assert [%{op: :hit, amount: 2}, %{op: :card_supply_gained}] =
             Enum.filter(trace, &(&1.op in [:hit, :card_supply_gained]))

    assert %{"hp" => 98, "hand" => ["BGDazed"]} = frame(next)
  end

  test "Taskmaster A1 starts at 15 HP, opens with one hit, and loops its red move" do
    enemy = Monsters.fetch!("BGSlaverBoss_a1")
    assert enemy.pattern.loop_start == 1
    {state, catalog} = initial(0)
    encounter = Encounter.new("Taskmaster A1", [{enemy, 0}])

    {combat, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    assert %{hp: 15, max_hp: 15} = State.actor!(combat.state, "@enemy/0")
    after_grey = end_round(combat)
    assert %{"hp" => 99, "hand" => [], "enemy_strength" => 0} = frame(after_grey)

    after_red = end_round(after_grey)

    assert %{"hp" => 97, "hand" => ["BGDazed"], "draw_count" => 0, "enemy_strength" => 1} =
             frame(after_red)

    assert %{"hp" => 94, "hand" => ["BGDazed"], "draw_count" => 0, "enemy_strength" => 2} =
             frame(end_round(after_red))
  end

  test "Taskmaster A12 hits before adding one Dazed and gaining Strength" do
    {state, catalog} = initial(0)
    encounter = Encounter.new("Taskmaster A12", [{Monsters.fetch!("BGSlaverBoss_a12"), 0}])

    {combat, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    {next, trace} = Combat.step(combat, :end_turn)

    assert [%{op: :hit, amount: 1}, %{op: :card_supply_gained}, %{op: :gain_strength, change: 1}] =
             Enum.filter(trace, &(&1.op in [:hit, :card_supply_gained, :gain_strength]))

    assert %{"hp" => 99, "hand" => ["BGDazed"], "draw_count" => 0, "enemy_strength" => 1} =
             frame(next)
  end

  test "the Blue Slaver in the Taskmaster encounter hits for three on faces 3 and 4" do
    {encounter, _, _} = Encounters.prepare("BoardGame:Taskmaster", 0, %{}, Spire.RNG.new(0))

    for {seed, face} <- [{4, 3}, {1, 4}] do
      {state, catalog} = initial(seed)
      {combat, _} = encounter |> Encounter.combat(state, catalog, "p") |> Combat.start()
      assert combat.state.die.face == face
      {_, trace} = Combat.step(combat, :end_turn)

      assert [%{amount: 3, target: "p"}] =
               for(%{op: :hit, source: "@enemy/0"} = hit <- trace, do: hit)
    end
  end

  test "each Book of Stabbing single-hit move targets the party and gains Strength" do
    for {suffix, opening_turns, damage} <- [{"", 1, 3}, {"_a1", 0, 3}, {"_a12", 0, 4}] do
      enemy = Monsters.fetch!("BGBookOfStabbing" <> suffix)
      {state, catalog} = initial(0)
      encounter = Encounter.new("Book of Stabbing", [{enemy, 0}])
      {combat, _} = encounter |> Encounter.combat(state, catalog, "p") |> Combat.start()
      combat = if opening_turns == 1, do: end_round(combat), else: combat
      move = EnemyPattern.move(enemy.pattern, combat.enemy_tracks["@enemy/0"])

      assert %Program{
               op: :sequence,
               arguments: [%Program{op: :hits, arguments: [_, [{:binding, :all_players}] | _]}, _]
             } = move.body

      player_hp = State.actor!(combat.state, "p").hp
      next = end_round(combat)
      assert State.actor!(next.state, "p").hp == player_hp - damage - opening_turns
      assert State.actor!(next.state, "@enemy/0").strength == opening_turns + 1
    end
  end

  test "each retail Darkling's three-damage hit heals only itself, up to eight HP" do
    {encounter, _, _} = Encounters.prepare("BoardGame:3 Darklings", 0, %{}, Spire.RNG.new(0))

    for {seed, face, acting} <- [{0, 6, "@enemy/0"}, {3, 1, "@enemy/1"}, {4, 3, "@enemy/2"}],
        {starting_hp, healed_hp} <- [{5, 7}, {7, 8}] do
      {state, catalog} = initial(seed)
      {combat, _} = encounter |> Encounter.combat(state, catalog, "p") |> Combat.start()
      assert combat.state.die.face == face

      wounded =
        Enum.reduce(combat.enemy_order, combat.state, fn id, state ->
          State.put_actor(state, id, %{State.actor!(state, id) | hp: starting_hp})
        end)

      {next, trace} = Combat.step(%{combat | state: wounded}, :end_turn)

      assert [%{amount: 3, target: "p"}] =
               for(%{op: :hit, source: ^acting} = hit <- trace, do: hit)

      for id <- combat.enemy_order do
        expected_hp = if id == acting, do: healed_hp, else: starting_hp
        assert %{hp: ^expected_hp, max_hp: 8} = State.actor!(next.state, id)
      end
    end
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

  test "Guardian enters Defensive Mode next round when its Attack 2 Block is broken" do
    bludgeon = Bludgeon.base()
    catalog = Catalog.new([bludgeon], %{"first" => bludgeon.key, "second" => bludgeon.key})

    state =
      State.new(%{"p" => Actor.new(:player, 30, 30)}, 42)
      |> State.put_zones("p", Zones.new(draw: ["first", "second"]))

    encounter = Encounter.new("guardian", [{Monsters.fetch!("BGTheGuardian"), 0}], boss: 0)

    {combat, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    after_charge = end_round(combat)
    assert State.actor!(after_charge.state, "@enemy/0").block == 5
    assert EnemyIntent.hit_count(after_charge.state, "@enemy/0") == 1

    after_bash = end_round(after_charge)
    assert State.actor!(after_bash.state, "p").hp == 22
    assert State.actor!(after_bash.state, "@enemy/0").block == 0

    restored = after_charge |> Codec.encode_combat() |> Codec.decode_combat()
    [copy] = State.zones!(restored.state, "p").hand
    {broken, _} = Combat.step(restored, {:play, Action.play_card(copy, "@enemy/0")})
    assert EnemyIntent.hit_count(broken.state, "@enemy/0") == 0
    assert State.actor!(broken.state, "p").hp == 28

    defense_a = end_round(broken)
    [copy] = State.zones!(defense_a.state, "p").hand
    {hide_reaction, _} = Combat.step(defense_a, {:play, Action.play_card(copy, "@enemy/0")})
    defense_a = finish_end_turn(hide_reaction)
    assert State.actor!(defense_a.state, "p").hp == 27
    attack_one = defense_a |> end_round() |> end_round()
    assert State.actor!(attack_one.state, "p").hp == 21
    assert Spire.PowerChange.sources(attack_one.state, "@enemy/0") == []
  end

  test "Centurion protects the Mystic and immediately switches its Block intent on ally defeat" do
    bludgeon = Bludgeon.upgraded()
    catalog = Catalog.new([bludgeon], %{"one" => bludgeon.key, "two" => bludgeon.key})

    state =
      State.new(%{"p" => Actor.new(:player, 30, 30)}, 42)
      |> State.put_zones("p", Zones.new(draw: ["one", "two"]))

    encounter =
      Encounter.new("pair", [
        {Monsters.fetch!("BGCenturion_B3"), 0},
        {Monsters.fetch!("BGHealer_H2S"), 0}
      ])

    {first, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    [copy] = State.zones!(first.state, "p").hand
    {first, _} = Combat.step(first, {:play, Action.play_card(copy, "@enemy/1")})
    second = end_round(first)
    assert second.state.die.face in 1..3
    assert EnemyIntent.hit_count(second.state, "@enemy/0") == 0

    continued = end_round(second)
    assert State.actor!(continued.state, "@enemy/1").block == 3
    assert State.actor!(continued.state, "@enemy/0").block == 0

    [copy] = State.zones!(second.state, "p").hand
    {defeated, _} = Combat.step(second, {:play, Action.play_card(copy, "@enemy/1")})
    assert State.actor!(defeated.state, "@enemy/1").hp == 0
    assert EnemyIntent.hit_count(defeated.state, "@enemy/0") == 1
    defeated = defeated |> Codec.encode_combat() |> Codec.decode_combat() |> finish_end_turn()

    assert State.actor!(defeated.state, "@enemy/0").strength ==
             State.actor!(second.state, "@enemy/0").strength + 1
  end

  test "Spiker starts with one Thorns and grows it on its T faces" do
    strike = StrikeRed.base()
    catalog = Catalog.new([strike], %{"strike" => strike.key})

    state =
      State.new(%{"p" => Actor.new(:player, 20, 20)}, 42)
      |> State.put_zones("p", Zones.new(draw: ["strike"]))

    encounter = Encounter.new("spiker", [{Monsters.fetch!("BGSpiker_2T"), 0}])

    {combat, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    assert combat.state.die.face in 4..6
    assert Spire.Power.attack_retaliation(combat.state, "@enemy/0") == 1

    {waiting, _} = Combat.step(combat, {:play, Action.play_card("strike", "@enemy/0")})
    after_thorns = finish_end_turn(waiting)
    assert State.actor!(after_thorns.state, "p").hp == 19
    after_growth = end_round(after_thorns)
    assert Spire.Power.attack_retaliation(after_growth.state, "@enemy/0") == 2
  end

  test "Lagavulin stays asleep through Block and shows stunned after opening HP loss" do
    strike = StrikeRed.base()
    catalog = Catalog.new([strike], %{"strike" => strike.key})

    state =
      State.new(%{"p" => Actor.new(:player, 20, 20)}, 42)
      |> State.put_zones("p", Zones.new(draw: ["strike"]))

    encounter = Encounter.new("lagavulin", [{Monsters.fetch!("BGLagavulin"), 0}])

    {combat, _} =
      encounter |> Encounter.combat(state, catalog, "p", hand_size: 1) |> Combat.start()

    id = "@enemy/0"
    act = {:play, Action.play_card("strike", id)}
    assert Combat.observe(combat).enemy_intents[id].idle_status == :sleeping

    blocked = %{
      combat
      | state: State.put_actor(combat.state, id, %{State.actor!(combat.state, id) | block: 1})
    }

    {still_asleep, _} = Combat.step(blocked, act)
    assert Combat.observe(still_asleep).enemy_intents[id].idle_status == :sleeping

    assert Combat.preview(combat, act).observation.enemy_intents[id].idle_status == :stunned
    {stunned, _} = Combat.step(combat, act)
    stunned = stunned |> Codec.encode_combat() |> Codec.decode_combat()
    assert Combat.observe(stunned).enemy_intents[id].idle_status == :stunned

    {next, trace} = Combat.step(stunned, :end_turn)
    assert %{op: :enemy_idle, owner: id, status: :stunned} in trace
    assert State.actor!(next.state, "p").hp == 20
    assert EnemyIntent.hit_count(next.state, id) == 1
    assert Combat.observe(next).enemy_intents[id].idle_status == nil
  end

  defp end_round(combat) do
    {next, _} = Combat.step(combat, :end_turn)
    finish_end_turn(next)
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

  defp facing_frame(combat) do
    player = State.actor!(combat.state, "p")
    zones = State.zones!(combat.state, "p")

    keys = fn copies ->
      copies |> Enum.map(&Catalog.card!(combat.catalog, combat.state, &1).key) |> Enum.sort()
    end

    %{
      "hp" => player.hp,
      "energy" => player.energy,
      "draw_blocked" => zones.draw_blocked,
      "damage_blocked" => Spire.Power.limit_outgoing_damage(combat.state, "p", 1) == 0,
      "hand" => keys.(zones.hand),
      "discard" => keys.(zones.discard),
      "draw_count" => length(zones.draw),
      "enemies" =>
        Enum.map(combat.enemy_order, fn id ->
          actor = State.actor!(combat.state, id)
          [actor.hp, actor.block, actor.strength]
        end)
    }
  end
end
