defmodule Spire.EnemyLayoutTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Card, Catalog, Codec, Combat, EnemyLayout, Program, Quantity, State, Zones}

  defp state do
    State.new(
      %{
        "p" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 5, 5),
        "b" => Actor.new(:enemy, 5, 5),
        "c" => Actor.new(:enemy, 5, 5),
        "boss" => Actor.new(:enemy, 20, 20)
      },
      42
    )
    |> EnemyLayout.put_row("c", 1)
    |> EnemyLayout.put_row("boss", 2)
    |> EnemyLayout.put_boss("boss")
    |> State.put_zones("p", Zones.new())
  end

  test "row membership includes a living Boss once and excludes defeated enemies" do
    initial = state()
    assert EnemyLayout.members(initial, 0) == ["a", "b", "boss"]
    assert EnemyLayout.members(initial, 1) == ["boss", "c"]
    assert EnemyLayout.members(initial, 2) == ["boss"]
    assert EnemyLayout.members(initial, 99) == ["boss"]
    assert EnemyLayout.row!(initial, "c") == 1

    defeated =
      initial
      |> State.put_actor("a", Actor.new(:enemy, 0, 5))
      |> State.put_actor("boss", Actor.new(:enemy, 0, 20))

    assert EnemyLayout.members(defeated, 0) == ["b"]
    assert EnemyLayout.members(defeated, 1) == ["c"]
    assert EnemyLayout.members(defeated, 2) == []
    assert EnemyLayout.observe(defeated).rows == EnemyLayout.observe(initial).rows
    assert EnemyLayout.observe(defeated).bosses == ["boss"]

    no_boss = EnemyLayout.put_boss(initial, nil)
    assert EnemyLayout.members(no_boss, 0) == ["a", "b"]
    assert EnemyLayout.members(no_boss, 2) == ["boss"]
    assert EnemyLayout.members(no_boss, 99) == []
  end

  test "trusted state and combat exchange preserve public layout while rejecting malformed or old payloads" do
    initial = state()
    encoded = Codec.encode_state(initial)
    assert Codec.decode_state(encoded) == initial
    assert Codec.encode_state(Codec.decode_state(encoded)) == encoded

    assert State.observe(initial).enemy_layout == %{
             rows: %{"a" => 0, "b" => 0, "c" => 1, "boss" => 2},
             bosses: ["boss"],
             player_rows: %{}
           }

    refute Map.has_key?(State.observe(initial), :rng)
    document = :json.decode(encoded)
    assert document["schema_version"] == 1

    invalid = [
      Map.put(document, "schema_version", 27),
      update_in(document, ["payload"], &Map.delete(&1, "enemy_layout")),
      put_in(document, ["payload", "enemy_layout", "rows"], %{}),
      put_in(document, ["payload", "enemy_layout", "rows", "p"], 0),
      put_in(document, ["payload", "enemy_layout", "rows", "c"], -1),
      put_in(document, ["payload", "enemy_layout", "rows", "c"], 1.0),
      put_in(document, ["payload", "enemy_layout", "boss"], "p"),
      put_in(document, ["payload", "enemy_layout", "boss"], "unknown"),
      put_in(document, ["payload", "enemy_layout", "unknown"], true)
    ]

    for bad <- invalid do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([idle], %{})
    enemies = ["a", "b", "c", "boss"]

    combat =
      Combat.new(initial, catalog, "p", enemies, Map.new(enemies, &{&1, Program.sequence([])}))

    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    bad = %{initial | enemy_layout: %EnemyLayout{rows: %{}, bosses: []}}
    assert_raise ArgumentError, fn -> Codec.encode_state(bad) end
    assert_raise ArgumentError, fn -> Combat.validate!(%{combat | state: bad}) end
  end

  test "Facing waits for start abilities and exposes only legal rows before normal play" do
    alias Spire.{
      DrawControl,
      Effect,
      EnemyMove,
      EnemyPattern,
      PowerChange,
      Reactions,
      Target,
      Trigger
    }

    count = Quantity.literal(:count, 1)
    energy = Quantity.literal(:energy, 1)
    target = Target.relative(:row_player)
    choose = Spire.Content.BoardGame.Powers.Surrounded.definition()
    different = Spire.Content.BoardGame.Powers.DifferentRows.definition()

    rules = %{
      "a" =>
        EnemyPattern.new(
          setup:
            Program.sequence([
              PowerChange.new(:apply_power, "p", choose, count),
              PowerChange.new(:apply_power, "a", different, count)
            ]),
          script: [
            EnemyMove.new(Program.sequence([]), facing: Effect.lose_energy(target, energy))
          ]
        ),
      "c" =>
        EnemyPattern.new(
          setup: PowerChange.new(:apply_power, "c", different, count),
          script: [EnemyMove.new(Program.sequence([]), facing: DrawControl.new(target, true))]
        )
    }

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 5, 5),
        "c" => Actor.new(:enemy, 5, 5)
      })
      |> State.put_zones("p", Zones.new())
      |> Reactions.register("energy", Trigger.new(:turn_start, Effect.gain_energy("p", energy)))

    catalog = Catalog.new([], %{})

    assert_raise ArgumentError, ~r/cannot share a row/, fn ->
      Combat.new(state, catalog, "p", ["a", "c"], rules) |> Combat.start()
    end

    {start, _} =
      state
      |> EnemyLayout.put_row("c", 1)
      |> Combat.new(catalog, "p", ["a", "c"], rules)
      |> Combat.start()

    assert [{:reaction, _} = reaction] = Combat.legal_actions(start)
    preview = Combat.preview(start, reaction)
    assert preview.status == :requires_choice
    assert preview.observation.legal_actions == [{:face_row, 0}, {:face_row, 1}]

    {choosing, _} = Combat.step(start, reaction)
    assert State.actor!(choosing.state, "p").energy == 4
    assert Codec.decode_combat(Codec.encode_combat(choosing)) == choosing

    assert Codec.decode_combat_action(Codec.encode_combat_action({:face_row, 1})) ==
             {:face_row, 1}

    {left, _} = Combat.step(choosing, {:face_row, 0})
    assert left.state.enemy_layout.player_rows == %{"p" => 0}
    assert State.actor!(left.state, "p").energy == 3
    refute State.zones!(left.state, "p").draw_blocked
    assert Combat.legal_actions(left) == [:end_turn]

    {right, _} = Combat.step(choosing, {:face_row, 1})
    assert right.state.enemy_layout.player_rows == %{"p" => 1}
    assert State.actor!(right.state, "p").energy == 4
    assert State.zones!(right.state, "p").draw_blocked
  end

  test "Shield and Spear can face the empty row after either enemy is defeated" do
    alias Spire.{Action, Effect, Encounter}
    alias Spire.Content.BoardGame.Encounters

    kill =
      Card.new(
        "kill",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.damage(Spire.Target.relative(:target), Quantity.literal(:damage, 50)),
        target: :enemy
      )

    catalog = Catalog.new([kill], %{"kill" => kill.key})

    player =
      State.new(%{"p" => Actor.new(:player, 100, 100)}, 42)
      |> State.put_zones("p", Zones.new(hand: ["kill"]))

    {encounter, _, _} =
      Encounters.prepare("BoardGame:Shield and Spear", 11, %{}, Spire.RNG.new(42))

    for {defeated, row} <- [{"@enemy/0", 0}, {"@enemy/1", 1}] do
      {start, _} =
        encounter |> Encounter.combat(player, catalog, "p", hand_size: 1) |> Combat.start()

      {ready, _} = Combat.step(start, {:face_row, 1})
      {won_row, _} = Combat.step(ready, {:play, Action.play_card("kill", defeated)})
      {choose, _} = Combat.step(won_row, :end_turn)
      assert Enum.sort(Combat.legal_actions(choose)) == [{:face_row, 0}, {:face_row, 1}]

      {empty, trace} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(choose)), {:face_row, row})

      assert empty.state.enemy_layout.player_rows["p"] == row
      refute Enum.any?(trace, &(&1.op in [:lose_energy, :draw_control, :gain_status_cards]))
      assert empty.phase == :play
    end
  end

  test "independent row and Boss assignments preserve resources, RNG and the original simulation" do
    initial = state()
    encoded = Codec.encode_state(initial)

    tasks =
      for {row, boss} <- [{0, "a"}, {1, "c"}, {7, nil}] do
        Task.async(fn ->
          Codec.decode_state(encoded)
          |> EnemyLayout.put_row("a", row)
          |> EnemyLayout.put_boss(boss)
        end)
      end

    [first, second, third] = Task.await_many(tasks)
    assert first.enemy_layout.bosses == ["a"]
    assert second.enemy_layout.bosses == ["c"]
    assert EnemyLayout.row!(third, "a") == 7
    assert third.enemy_layout.bosses == []

    for changed <- [first, second, third] do
      assert changed.actors == initial.actors
      assert changed.rng == initial.rng
      assert changed.reactions == initial.reactions
    end

    assert Codec.encode_state(initial) == encoded
    assert EnemyLayout.row!(initial, "a") == 0
    assert initial.enemy_layout.bosses == ["boss"]
    reversed = %{initial | actors: Map.new(Enum.reverse(Map.to_list(initial.actors)))}
    assert EnemyLayout.members(reversed, 0) == EnemyLayout.members(initial, 0)
    assert Codec.encode_state(reversed) == encoded
  end

  test "defaults place all enemies in row zero; only enemies can own rows or be the Boss" do
    initial = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 5, 5)})
    assert EnemyLayout.observe(initial) == %{rows: %{"e" => 0}, bosses: [], player_rows: %{}}
    assert EnemyLayout.members(initial, 0) == ["e"]

    for row <- [-1, 0.0, true, nil, "0"] do
      assert_raise ArgumentError, fn -> EnemyLayout.put_row(initial, "e", row) end
      assert_raise ArgumentError, fn -> EnemyLayout.members(initial, row) end
    end

    assert_raise KeyError, fn -> EnemyLayout.put_row(initial, "p", 0) end
    assert_raise KeyError, fn -> EnemyLayout.row!(initial, "missing") end
    assert_raise ArgumentError, fn -> EnemyLayout.put_boss(initial, "p") end
    assert_raise ArgumentError, fn -> EnemyLayout.put_boss(initial, "missing") end
    players_only = State.new(%{"p" => Actor.new(:player, 10, 10)})
    assert EnemyLayout.observe(players_only) == %{rows: %{}, bosses: [], player_rows: %{}}
  end
end
