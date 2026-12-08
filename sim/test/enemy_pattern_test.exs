defmodule Spire.EnemyPatternTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    Condition,
    EnemyMove,
    EnemyPattern,
    EnemyTrack,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/enemy_patterns.json") |> File.read!() |> :json.decode()

  defp hit(amount \\ 1),
    do:
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, amount)
      ])

  defp block, do: Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))

  defp grow_hit,
    do:
      Program.sequence([
        Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1)),
        hit(2)
      ])

  defp pattern(kind) do
    die = [
      EnemyMove.new(hit(), faces: [1, 2, 3]),
      EnemyMove.new(grow_hit(),
        faces: [4, 5, 6],
        intent: Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))
      )
    ]

    case kind do
      "die" ->
        EnemyPattern.new(die_moves: die)

      "hybrid" ->
        EnemyPattern.new(
          die_moves: die,
          script: [
            EnemyMove.new(block()),
            EnemyMove.new(
              Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1))
            )
          ]
        )

      "loop" ->
        EnemyPattern.new(
          script: [EnemyMove.new(block()), EnemyMove.new(hit()), EnemyMove.new(grow_hit())],
          loop_start: 1
        )

      "jump" ->
        EnemyPattern.new(
          script: [
            EnemyMove.new(block(), next_index: 2),
            EnemyMove.new(hit(7)),
            EnemyMove.new(hit(), next_index: 0)
          ]
        )
    end
  end

  defp combat(pattern, seed) do
    state =
      State.new(
        %{"player" => Actor.new(:player, 100, 100), "enemy" => Actor.new(:enemy, 30, 30)},
        seed
      )
      |> State.put_zones("player", Zones.new())

    Combat.new(state, Catalog.new([], %{}), "player", ["enemy"], %{"enemy" => pattern})
  end

  defp assert_snapshot(combat, expected) do
    assert combat.phase == :play
    track = combat.enemy_tracks["enemy"]
    assert State.actor!(combat.state, "player").hp == expected["hp"]
    assert State.actor!(combat.state, "enemy").block == expected["enemy_block"]
    assert State.actor!(combat.state, "enemy").strength == expected["enemy_strength"]
    assert combat.turn == expected["turn"]
    assert track.turns_taken == expected["turns_taken"]

    assert track.forced_index ==
             if(expected["forced_index"] == :null, do: nil, else: expected["forced_index"])

    assert track.selection.index == expected["index"]
    assert Atom.to_string(track.selection.kind) == expected["kind"]
    assert combat.state.die.face == expected["face"]
    assert combat.state.rng.state == expected["rng_state"]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "die, opening scripts, loops, jumps and intent effects agree with Python replays" do
    for example <- @fixtures["cases"] do
      pattern = pattern(example["kind"])
      assert Codec.decode_enemy_pattern(Codec.encode_enemy_pattern(pattern)) == pattern
      {combat, _} = Combat.start(combat(pattern, example["seed"]))
      assert_snapshot(combat, example["initial"])

      Enum.reduce(example["turns"], combat, fn expected, combat ->
        preview = Combat.preview(combat, :end_turn)
        assert preview.status == :requires_chance
        assert preview.blocked_effect.op == :roll_die
        assert preview.observation.enemy_intents["enemy"] == nil
        {next, _} = Combat.step(combat, :end_turn)
        assert_snapshot(next, expected)
        next
      end)
    end
  end

  test "multiple die-selected enemies use one shared face and consume only one roll" do
    combat = combat(pattern("die"), 42)

    state = %{
      combat.state
      | actors: Map.put(combat.state.actors, "second", Actor.new(:enemy, 30, 30)),
        enemy_layout: %{
          combat.state.enemy_layout
          | rows: Map.put(combat.state.enemy_layout.rows, "second", 0)
        }
    }

    combat =
      Combat.new(state, combat.catalog, "player", ["enemy", "second"], %{
        "enemy" => pattern("die"),
        "second" => pattern("die")
      })

    {next, trace} = Combat.start(combat)
    assert Enum.count(trace, &(&1.op == :roll_die)) == 1
    assert next.enemy_tracks["enemy"].selection == next.enemy_tracks["second"].selection
    {_die, rng} = Spire.Die.roll(Spire.RNG.new(42))
    assert next.state.rng == rng
  end

  test "conditional next positions use current resources and preserve branch structure" do
    condition =
      Condition.compare(
        :lt,
        Quantity.resource(Target.relative(:self), :hp),
        Quantity.literal(:hp, 5)
      )

    pattern =
      EnemyPattern.new(
        script: [
          EnemyMove.new(block(), branches: [{condition, 2}], next_index: 1),
          EnemyMove.new(hit()),
          EnemyMove.new(hit(2))
        ],
        loop_start: 0
      )

    track = EnemyPattern.select(pattern, %EnemyTrack{}, 1)
    state = State.new(%{"enemy" => Actor.new(:enemy, 3, 10)})
    next = EnemyPattern.advance(pattern, track, state, %{self: "enemy"})
    assert next.forced_index == 2
    assert EnemyPattern.select(pattern, next, 6).selection.index == 2
    high = State.put_actor(state, "enemy", Actor.new(:enemy, 8, 10))
    assert EnemyPattern.advance(pattern, track, high, %{self: "enemy"}).forced_index == 1
    assert Codec.decode_enemy_pattern(Codec.encode_enemy_pattern(pattern)) == pattern
  end

  test "acts-last moves retain base order within their delayed group" do
    state =
      State.new(%{
        "player" => Actor.new(:player, 1, 1),
        "slow" => Actor.new(:enemy, 5, 5),
        "fast" => Actor.new(:enemy, 5, 5)
      })
      |> State.put_zones("player", Zones.new())

    slow = EnemyPattern.new(script: [EnemyMove.new(hit(), acts_last: true)], loop_start: 0)
    fast = EnemyPattern.fixed(hit())

    combat =
      Combat.new(state, Catalog.new([], %{}), "player", ["slow", "fast"], %{
        "slow" => slow,
        "fast" => fast
      })

    {combat, _} = Combat.start(combat)
    {next, trace} = Combat.step(combat, :end_turn)
    assert next.phase == :lost
    assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.source) == ["fast"]
  end

  test "each enemy applies its own setup rules once before the first round" do
    state =
      State.new(%{
        "player" => Actor.new(:player, 20, 20),
        "a" => Actor.new(:enemy, 5, 5),
        "b" => Actor.new(:enemy, 5, 5)
      })
      |> State.put_zones("player", Zones.new())

    pattern =
      EnemyPattern.new(
        script: [EnemyMove.new(hit())],
        setup: Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1))
      )

    combat =
      Combat.new(state, Catalog.new([], %{}), "player", ["a", "b"], %{
        "a" => pattern,
        "b" => pattern
      })

    {combat, trace} = combat |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()

    assert Enum.take(Enum.map(trace, & &1.op), 3) == [
             :combat_setup,
             :gain_strength,
             :gain_strength
           ]

    assert combat.state.actors["a"].strength == 1
    assert combat.state.actors["b"].strength == 1
    {next, _} = Combat.step(combat, :end_turn)
    assert next.state.actors["player"].hp == 16
    assert next.state.actors["a"].strength == 1
    assert next.state.actors["b"].strength == 1
  end

  test "enemy turns follow board rows and placement before delayed actions and the Boss" do
    placement = ["boss", "bottom", "top-left", "top-right", "late"]

    state =
      placement
      |> Map.new(&{&1, Actor.new(:enemy, 5, 5)})
      |> Map.put("player", Actor.new(:player, 20, 20))
      |> State.new()
      |> State.put_zones("player", Zones.new())
      |> Spire.EnemyLayout.put_row("bottom", 1)
      |> Spire.EnemyLayout.put_boss("boss")

    rules =
      Map.new(placement, fn id ->
        {id, EnemyPattern.new(script: [EnemyMove.new(hit(), acts_last: id == "late")])}
      end)

    combat = Combat.new(state, Catalog.new([], %{}), "player", placement, rules)
    {combat, _} = Combat.start(combat)
    {_, trace} = Combat.step(combat, :end_turn)

    assert for(%{op: :hit, source: id} <- trace, do: id) ==
             ["top-left", "top-right", "bottom", "late", "boss"]
  end

  test "enemy Block reset honors the same typed retention as player Block" do
    power = Spire.Content.BoardGame.Powers.Barricade.definition()

    setup =
      Spire.PowerChange.new(
        :apply_power,
        Target.relative(:self),
        power,
        Quantity.literal(:count, 1)
      )

    keeper = EnemyPattern.new(script: [EnemyMove.new(block())], setup: setup)

    initial =
      State.new(%{
        "player" => Actor.new(:player, 20, 20),
        "keeper" => Actor.new(:enemy, 5, 5, block: 3),
        "ordinary" => Actor.new(:enemy, 5, 5, block: 3)
      })
      |> State.put_zones("player", Zones.new())

    combat =
      Combat.new(initial, Catalog.new([], %{}), "player", ["keeper", "ordinary"], %{
        "keeper" => keeper,
        "ordinary" => EnemyPattern.fixed(block())
      })

    {combat, _} = combat |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
    {next, _} = Combat.step(combat, :end_turn)
    assert next.state.actors["keeper"].block == 4
    assert next.state.actors["ordinary"].block == 1
  end

  test "party targeting stays explicit in the definition and resolves to the solo player" do
    party = Target.relative(:all_players)
    hit = Program.hits(Target.relative(:self), [party], [Quantity.literal(:damage, 2)])
    pattern = EnemyPattern.fixed(hit)
    assert Codec.decode_enemy_pattern(Codec.encode_enemy_pattern(pattern)) == pattern
    assert Program.mechanics(hit).targets == [%{binding: :all_players}]

    state =
      State.new(%{"solo" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 5, 5)})
      |> State.put_zones("solo", Zones.new())

    combat = Combat.new(state, Catalog.new([], %{}), "solo", ["e"], %{"e" => pattern})
    {combat, _} = Combat.start(combat)
    assert Spire.EnemyIntent.hit_count(combat.state, "e") == 1
    {next, _} = Combat.step(combat, :end_turn)
    assert next.state.actors["solo"].hp == 8
  end

  test "invalid face coverage, loops, transitions and serialized positions fail explicitly" do
    assert_raise ArgumentError, fn ->
      EnemyPattern.new(die_moves: [EnemyMove.new(hit(), faces: [1])])
    end

    assert_raise ArgumentError, fn -> EnemyPattern.new(die_moves: [EnemyMove.new(hit())]) end

    assert_raise ArgumentError, fn ->
      EnemyPattern.new(script: [EnemyMove.new(hit())], loop_start: 1)
    end

    assert_raise ArgumentError, fn ->
      EnemyPattern.new(script: [EnemyMove.new(hit(), next_index: 2)])
    end

    assert_raise ArgumentError, fn ->
      EnemyPattern.validate_track!(pattern("die"), %EnemyTrack{
        selection: %{kind: :die, index: 99}
      })
    end
  end
end
