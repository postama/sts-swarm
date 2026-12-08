defmodule Spire.DieTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Action,
    Card,
    Catalog,
    Codec,
    Combat,
    Condition,
    Die,
    Effect,
    EnemyIntent,
    EnemyMove,
    EnemyPattern,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/die.json") |> File.read!() |> :json.decode()

  test "enemy die rerolls update all die actions and do not open another lock window" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 20, 20),
        "first" => Actor.new(:enemy, 20, 20),
        "second" => Actor.new(:enemy, 20, 20),
        "fixed" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new(draw: ["test-card"]))
      |> Reactions.register(
        "on_lock",
        Trigger.new(:die_locked, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )

    card =
      Card.new("reroll", Quantity.literal(:energy, 0), :skill, Effect.reroll_enemy_die("first"))

    catalog = Catalog.new([card], %{"test-card" => card.key})

    rules =
      for id <- ["first", "second"], into: %{} do
        moves =
          for face <- 1..6 do
            body = Program.hits(id, ["p"], List.duplicate(Quantity.literal(:damage, 1), face))
            EnemyMove.new(body, faces: [face])
          end

        {id, EnemyPattern.new(die_moves: moves)}
      end

    rules = Map.put(rules, "fixed", Program.hits("fixed", ["p"], [Quantity.literal(:damage, 1)]))

    {pending, _} =
      Combat.new(state, catalog, "p", ["first", "second", "fixed"], rules) |> Combat.start()

    [reaction] = Combat.legal_actions(pending)
    {combat, _} = Combat.step(pending, reaction)
    action = {:play, Action.play_card("test-card")}
    preview = Combat.preview(combat, action)
    assert preview.status == :requires_chance
    assert preview.blocked_effect.outcomes == Die.outcomes()
    assert preview.observation.state.die.face == combat.state.die.face

    {next, trace} = Combat.step(combat, action)
    refute next.state.die.face == combat.state.die.face
    assert next.state.die.initial == combat.state.die.initial
    assert next.state.die.locked
    assert next.state.reactions.pending == []
    assert [%{face: rolled}] = Enum.filter(trace, &(&1.op == :reroll_enemy_die))
    assert EnemyIntent.hit_count(next.state, "first") == rolled
    assert EnemyIntent.hit_count(next.state, "second") == rolled
    assert EnemyIntent.hit_count(next.state, "fixed") == 1
    assert Codec.decode_combat(Codec.encode_combat(next)) == next
  end

  test "shared rolls match Python faces and exact RNG advancement" do
    for example <- @fixtures["cases"] do
      state = State.new(%{"player" => Actor.new(:player, 10, 10)}, example["seed"])

      Enum.reduce(example["rolls"], state, fn roll, state ->
        {next, result} = Resolver.resolve(state, Effect.roll_die("player"))
        assert result.face == roll["face"]
        assert next.rng.state == roll["rng_state"]
        assert next.die.initial == next.die.face
        refute next.die.locked
        assert Codec.decode_state(Codec.encode_state(next)) == next
        next
      end)
    end
  end

  test "previews expose six equally weighted outcomes without consulting the RNG" do
    a = State.new(%{"player" => Actor.new(:player, 10, 10)}, 0)
    b = %{a | rng: Spire.RNG.new(42)}
    effect = Effect.roll_die("player")
    assert Resolver.preview(a, effect) == Resolver.preview(b, effect)
    assert Resolver.preview(a, effect).effect.outcomes == Die.outcomes()
    program = Program.sequence([effect, Effect.gain_block("player", Quantity.literal(:block, 1))])
    preview = Program.preview(a, program)
    assert preview.status == :requires_chance
    assert preview.trace == []
    assert preview.observation.die.face == nil
    assert preview.observation.actors["player"].block == 0
    assert preview.blocked_effect.outcomes == Die.outcomes()
    assert Codec.decode_rule(Codec.encode_rule(program)) == program
  end

  test "locked-face conditions and start abilities share a window after drawing" do
    state =
      State.new(%{"player" => Actor.new(:player, 10, 10), "enemy" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("player", Zones.new())

    condition = Condition.compare(:eq, Quantity.shared(:die_face), Quantity.literal(:die_face, 6))

    ability =
      Trigger.new(:die_locked, Effect.gain_block("player", Quantity.literal(:block, 1)),
        condition: condition
      )

    ordinary =
      Trigger.new(:turn_start, Effect.gain_energy("player", Quantity.literal(:energy, 1)))

    state = state |> Reactions.register("die", ability) |> Reactions.register("start", ordinary)

    combat =
      Combat.new(state, Catalog.new([], %{}), "player", ["enemy"], %{
        "enemy" => Program.sequence([])
      })

    {combat, trace} = Combat.start(combat)
    assert combat.state.die.face == 6
    assert combat.state.die.locked
    assert Enum.count(trace, &(&1.op == :roll_die)) == 1
    assert length(Combat.legal_actions(combat)) == 2
    assert Enum.uniq(Enum.map(combat.state.reactions.pending, & &1.batch)) |> length() == 1
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    assert Codec.decode_trigger(Codec.encode_trigger(ability)) == ability
  end

  test "a future round roll is a chance boundary even with no cards left to draw" do
    state =
      State.new(%{"player" => Actor.new(:player, 10, 10), "enemy" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("player", Zones.new())

    combat =
      Combat.new(state, Catalog.new([], %{}), "player", ["enemy"], %{
        "enemy" => Program.sequence([])
      })

    {combat, _} = Combat.start(combat)
    preview = Combat.preview(combat, :end_turn)
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :roll_die
    assert preview.observation.state.die.face == nil
    assert preview.observation.turn == 2
    assert preview.observation.phase == :roll
    {next, _} = Combat.step(combat, :end_turn)
    assert next.state.die.locked
    assert next.turn == 2
    assert next.phase == :play

    assert_raise ArgumentError, "the round die is locked", fn ->
      Resolver.resolve(next.state, Effect.roll_die("player"))
    end
  end
end
