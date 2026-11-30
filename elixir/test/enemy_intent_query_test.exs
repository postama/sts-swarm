defmodule Spire.EnemyIntentQueryTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    Condition,
    Effect,
    EnemyIntent,
    EnemySelection,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  test "support actions select other living attackers without counting their own Power grants as hits" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 10, 10),
        "b" => Actor.new(:enemy, 10, 10),
        "idle" => Actor.new(:enemy, 10, 10),
        "dead" => Actor.new(:enemy, 0, 10)
      })

    grant =
      Spire.PowerChange.new(
        :apply_power,
        Target.relative(:chosen_enemy),
        Spire.Power.new("watch", []),
        Quantity.literal(:count, 1)
      )

    support = fn owner -> Program.each_enemy(EnemySelection.other_attacking(owner), grant) end
    attack = fn owner -> Program.hits(owner, ["p"], [Quantity.literal(:damage, 2)]) end

    state = %{
      state
      | enemy_intents: %{
          "a" => Program.sequence([attack.("a"), support.("a")]),
          "b" => Program.sequence([attack.("b"), support.("b")]),
          "idle" => Program.sequence([])
        }
    }

    state = state |> Codec.encode_state() |> Codec.decode_state()
    assert EnemyIntent.attacking_count(state) == 2
    {done, _} = Program.run(state, support.("a"))
    assert Map.keys(done.powers) == ["b"]
  end

  test "actual Python declarations count attackers once, all hit icons and zero-damage hits" do
    assert Spire.IntentFixture.verify("enemy_intent_queries") == 48
  end

  test "typed intent reads compose with repeat, snapshot, conditions and target binding" do
    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
    hit = Program.hits("e", ["p"], [Quantity.literal(:damage, 0)])

    body =
      Program.snapshot(Quantity.literal(:count, 2), Program.repeat(Quantity.saved(:count), hit))

    body =
      Program.conditional(
        Condition.compare(:eq, Quantity.resource("e", :weak), Quantity.literal(:weak, 0)),
        body,
        Program.sequence([])
      )

    state = %{state | enemy_intents: %{"e" => body}}

    quantity =
      Quantity.intended_hits(Target.relative(:target)) |> Quantity.bind_targets(%{target: "e"})

    assert Quantity.evaluate(quantity, state) == 2
    grant = Effect.gain_block("p", Quantity.as(:block, quantity))
    assert Codec.decode_rule(Codec.encode_rule(grant)) == grant
    {done, _} = Program.run(state, grant)
    assert State.actor!(done, "p").block == 2
    assert State.observe(done).enemy_intents["e"] == Program.mechanics(body)
    assert Codec.decode_state(Codec.encode_state(done)) == done
    weak = State.put_actor(state, "e", %{State.actor!(state, "e") | weak: 1})
    assert Quantity.evaluate(quantity, weak) == 0
    dead = State.put_actor(state, "e", %{State.actor!(state, "e") | hp: 0})
    assert Quantity.evaluate(quantity, dead) == 0
  end

  test "combat publishes only selected moves and rejects stale worker copies" do
    hit =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 1)
      ])

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new())

    initial = Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => hit})
    assert initial.state.enemy_intents == %{}
    {ready, _} = Combat.start(initial)
    assert Quantity.evaluate(Quantity.shared(:attacking_enemy_count), ready.state) == 1
    preview = Combat.preview(ready, :end_turn)
    assert preview.status == :requires_chance
    assert preview.observation.enemy_intents["e"] == nil
    assert preview.observation.enemy_intents != State.observe(ready.state).enemy_intents
    tampered = %{ready | state: %{ready.state | enemy_intents: %{"e" => Program.sequence([])}}}
    assert_raise ArgumentError, fn -> Combat.validate!(tampered) end

    assert_raise ArgumentError, fn ->
      Spire.EnemyIntent.validate_state!(%{state | enemy_intents: %{"p" => hit}})
    end

    assert_raise KeyError, fn -> Quantity.evaluate(Quantity.intended_hits("e"), state) end
  end

  test "changing the observed die updates the query before lock and hides the next unknown roll" do
    own = Target.relative(:self)
    target = Target.relative(:target)
    hit = Program.hits(own, [target], [Quantity.literal(:damage, 0)])

    pattern =
      Spire.EnemyPattern.new(
        die_moves: [
          Spire.EnemyMove.new(hit, faces: [1, 2, 3]),
          Spire.EnemyMove.new(Program.repeat(Quantity.literal(:count, 3), hit), faces: [4, 5, 6])
        ]
      )

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new())
      |> Spire.DieControl.register("select", Spire.DieControl.new(:select))

    combat = Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => pattern})
    {tentative, _} = Combat.start(combat)
    {low, _} = Combat.step(tentative, {:die_control, "select", 1})
    assert Quantity.evaluate(Quantity.intended_hits("e"), low.state) == 1
    {high, _} = Combat.step(low, {:die_control, "select", 6})
    assert Quantity.evaluate(Quantity.intended_hits("e"), high.state) == 3
    {locked, _} = Combat.step(high, :lock_die)
    assert locked.phase == :play
    assert Quantity.evaluate(Quantity.intended_hits("e"), locked.state) == 3
    assert Codec.decode_combat(Codec.encode_combat(locked)) == locked
  end
end
