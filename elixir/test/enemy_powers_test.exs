defmodule Spire.EnemyPowersTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Effect,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger
  }

  test "outgoing damage caps apply to hits and sourced effects without touching direct HP loss" do
    state =
      State.new(%{
        "p1" => Actor.new(:player, 15, 15, strength: 2),
        "p2" => Actor.new(:player, 15, 15),
        "e" => Actor.new(:enemy, 15, 15, block: 2, vulnerable: 1)
      })

    cap = Spire.Content.BoardGame.Powers.ZeroDamage.definition()
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "p1", cap, count(1)))
    state = state |> Codec.encode_state() |> Codec.decode_state()
    damage = Quantity.literal(:damage, 3)
    skill_damage = Effect.damage_from("p1", Spire.EnemySelection.all(), damage)
    assert Codec.decode_rule(Codec.encode_rule(skill_damage)) == skill_damage

    {state, _} = Program.run(state, skill_damage)
    {state, trace} = Program.run(state, Program.hits("p1", ["e"], [damage, damage]))
    assert for(%{op: :hit, amount: amount} <- trace, do: amount) == [0, 0]
    assert %{hp: 15, block: 2} = State.actor!(state, "e")

    {state, _} = Program.run(state, Effect.damage_from("p2", "e", damage))
    {state, _} = Program.run(state, Effect.lose_hp("e", Quantity.literal(:hp, 2)))
    {state, _} = Program.run(state, Effect.damage_from("e", "p1", damage))
    assert State.actor!(state, "e").hp == 12
    assert State.actor!(state, "p1").hp == 12

    {state, _} = PowerChange.expire_after_end_turn(state, "p1")
    {state, _} = Program.run(state, skill_damage)
    assert State.actor!(state, "e").hp == 9
  end

  alias Spire.Content.BoardGame.Powers.{
    Enraged,
    Flight,
    ModeShift,
    OrbWalker,
    PainfulStabs,
    Reactive,
    Ritual,
    SharpHide,
    Slow,
    SpikerThorns,
    SporeCloud,
    VulnerableWatch
  }

  test "Spiker Thorns scale with their owner's stacks and cap at five" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 10, 10),
        "other" => Actor.new(:enemy, 10, 10),
        "p" => Actor.new(:player, 10, 10)
      })

    power = SpikerThorns.definition()
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(3)))
    assert Spire.Power.attack_retaliation(state, "e") == 3
    assert Spire.Power.attack_retaliation(state, "other") == 0
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(4)))
    assert Spire.Power.attack_retaliation(state, "e") == 5
  end

  test "Reactive queues a reroll for an unblocked Attack hit while the owner survives" do
    state =
      State.new(%{"e" => Actor.new(:enemy, 4, 4, block: 1), "p" => Actor.new(:player, 10, 10)})

    {state, _} = Spire.Resolver.resolve(state, Effect.roll_die("p"))
    state = %{state | die: Spire.Die.lock(state.die)}

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", Reactive.definition(), count(1))
      )

    hit = fn amount ->
      Spire.VirtualAttack.new("p", Program.hits("p", ["e"], [Quantity.literal(:damage, amount)]))
    end

    {blocked, _} = Program.run(state, hit.(1))
    assert Reactions.available(blocked) == []

    {damaged, _} = Program.run(blocked, hit.(2))
    [reaction] = Reactions.available(damaged)
    assert Reactions.preview(damaged, reaction).blocked_effect.op == :reroll_enemy_die
    {rerolled, _} = Reactions.resolve(damaged, reaction)
    assert rerolled.rng != damaged.rng

    {defeated, _} = Program.run(blocked, hit.(4))
    assert Reactions.available(defeated) == []
  end

  test "the Vulnerable watcher resolves only for an attacking owner before its action" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 6, 6),
        "other" => Actor.new(:enemy, 6, 6),
        "p" => Actor.new(:player, 10, 10, vulnerable: 2)
      })

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", VulnerableWatch.definition(), count(1))
      )

    state = %{state | enemy_intents: %{"e" => Program.sequence([])}}
    state = Reactions.record(state, Event.new(:enemy_turn_start, "e", count(1)))
    assert Reactions.available(state) == []

    attack = Program.hits("e", ["p"], [Quantity.literal(:damage, 2)])
    state = %{state | enemy_intents: %{"e" => attack}}
    state = Reactions.record(state, Event.new(:enemy_turn_start, "other", count(1)))
    assert Reactions.available(state) == []

    state = Reactions.record(state, Event.new(:enemy_turn_start, "e", count(1)))
    state = state |> Codec.encode_state() |> Codec.decode_state()
    [reaction] = Reactions.available(state)
    {state, _} = Reactions.resolve(state, reaction)
    assert State.actor!(state, "p").vulnerable == 1

    {state, _, []} = PowerChange.tick_enemy_action(state, "e")
    assert PowerChange.sources(state, "e") == []
  end

  test "Mode Shift keeps leftover Block for the branch and clears it after the action" do
    state =
      State.new(%{"e" => Actor.new(:enemy, 10, 10, block: 4), "p" => Actor.new(:player, 10, 10)})

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", ModeShift.definition(), count(1))
      )

    state = state |> Codec.encode_state() |> Codec.decode_state()
    assert Spire.Power.retained_on_reset(state, "e", :block) == 4

    condition = Spire.Condition.bind_targets(ModeShift.blocked?(), %{self: "e"})
    assert Spire.Condition.evaluate(condition, state)

    {state, _, [expiry]} = PowerChange.tick_enemy_action(state, "e")
    {state, _} = Program.run(state, expiry)
    assert State.actor!(state, "e").block == 0
    refute Spire.Condition.evaluate(condition, state)
    assert PowerChange.sources(state, "e") == []
  end

  test "Sharp Hide reacts to an Attack by any player while its owner lives" do
    state =
      State.new(%{
        "guardian" => Actor.new(:enemy, 5, 5),
        "other" => Actor.new(:enemy, 5, 5),
        "p1" => Actor.new(:player, 10, 10),
        "p2" => Actor.new(:player, 10, 10, block: 1)
      })

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "guardian", SharpHide.definition(), count(1))
      )

    state = Reactions.record(state, Event.new(:skill_played, "p2", count(1)))
    assert Reactions.available(state) == []
    state = Reactions.record(state, Event.new(:attack_played, "p2", count(1)))
    state = state |> Codec.encode_state() |> Codec.decode_state()
    [reaction] = Reactions.available(state)
    {state, _} = Reactions.resolve(state, reaction)
    assert %{hp: 10, block: 0} = State.actor!(state, "p2")

    state = Reactions.record(state, Event.new(:attack_played, "p1", count(1)))
    [reaction] = Reactions.available(state)
    {state, _} = Reactions.resolve(state, reaction)
    assert %{hp: 9} = State.actor!(state, "p1")
  end

  test "Enraged reacts to the player who played a Skill and deals blockable non-hit damage" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 5, 5),
        "p1" => Actor.new(:player, 10, 10),
        "p2" => Actor.new(:player, 10, 10, block: 1)
      })

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", Enraged.definition(), count(2))
      )

    state = Reactions.record(state, Event.new(:attack_played, "p1", count(1)))
    assert Reactions.available(state) == []
    state = Reactions.record(state, Event.new(:skill_played, "p2", count(1)))
    state = state |> Codec.encode_state() |> Codec.decode_state()
    [reaction] = Reactions.available(state)

    assert {next, [%{op: :reaction_resolved}, %{op: :damage}]} =
             Reactions.resolve(state, reaction)

    assert State.actor!(next, "p1").hp == 10
    assert %{hp: 9, block: 0} = State.actor!(next, "p2")
  end

  test "Orb Walker Strength resolves only at the owning enemy's turn end" do
    state = State.new(%{"e1" => Actor.new(:enemy, 5, 5), "e2" => Actor.new(:enemy, 5, 5)})

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e1", OrbWalker.definition(), count(1))
      )

    state = Reactions.record(state, Event.new(:enemy_turn_end, "e2", count(1)))
    state = Reactions.record(state, Event.new(:enemy_turn_start, "e1", count(1)))
    assert Reactions.available(state) == []
    state = Reactions.record(state, Event.new(:enemy_turn_end, "e1", count(1)))
    [reaction] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, reaction)
    assert State.actor!(next, "e1").strength == 1
    assert State.actor!(next, "e2").strength == 0
  end

  test "Flying limits each modified hit before Block and leaves direct damage alone" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 2),
        "e" => Actor.new(:enemy, 10, 10, block: 1, vulnerable: 1)
      })

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", Flight.definition(), count(1))
      )

    state = state |> Codec.encode_state() |> Codec.decode_state()
    damage = Quantity.literal(:damage, 3)
    {next, trace} = Program.run(state, Program.hits("p", ["e"], [damage, damage]))
    assert for(%{op: :hit, amount: amount} <- trace, do: amount) == [1, 1]
    assert %{hp: 9, block: 0, vulnerable: 0} = State.actor!(next, "e")
    {next, _} = Program.run(next, Effect.damage("e", damage))
    assert State.actor!(next, "e").hp == 6
  end

  test "Spore Cloud affects the solo player after its owner's defeat only during ongoing combat" do
    for remaining <- [0, 1] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "cloud" => Actor.new(:enemy, 1, 1),
          "other" => Actor.new(:enemy, remaining, 1)
        })

      {state, _} =
        PowerChange.resolve(
          state,
          PowerChange.new(:apply_power, "cloud", SporeCloud.definition(), count(1))
        )

      state = state |> Codec.encode_state() |> Codec.decode_state()
      {state, _} = Program.run(state, Effect.damage("cloud", Quantity.literal(:damage, 1)))
      assert PowerChange.sources(state, "cloud") == []

      case Reactions.available(state) do
        [] ->
          assert remaining == 0

        [reaction] ->
          assert remaining == 1
          {next, _} = Reactions.resolve(state, reaction)
          assert State.actor!(next, "p").vulnerable == 1
      end
    end
  end

  test "Ritual adds Strength after the hit on each enemy action" do
    power = PowerChange.new(:apply_power, "e", Ritual.definition(), count(1))
    hit = Program.hits("e", ["p"], [Quantity.literal(:damage, 1)])
    pattern = Spire.EnemyPattern.new(script: [Spire.EnemyMove.new(hit)], setup: power)

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 5, 5)})
      |> State.put_zones("p", Spire.Zones.new())

    initial = Spire.Combat.new(state, Spire.Catalog.new([], %{}), "p", ["e"], %{"e" => pattern})
    {started, _} = Spire.Combat.start(initial)
    {first, _} = Spire.Combat.step(started, :end_turn)
    assert State.actor!(first.state, "p").hp == 9
    [reaction] = Spire.Combat.legal_actions(first)
    {second, _} = Spire.Combat.step(first, reaction)
    assert State.actor!(second.state, "e").strength == 1
    {third, _} = Spire.Combat.step(second, :end_turn)
    assert State.actor!(third.state, "p").hp == 7
  end

  test "Slow adds one per hit before doubling, without affecting direct damage" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 12, 12, vulnerable: 1)
      })

    {state, _} =
      PowerChange.resolve(state, PowerChange.new(:apply_power, "e", Slow.definition(), count(1)))

    assert Codec.decode_state(Codec.encode_state(state)) == state
    one = Quantity.literal(:damage, 1)
    {next, trace} = Program.run(state, Program.hits("p", ["e"], [one, one]))
    assert for(%{op: :hit, amount: amount} <- trace, do: amount) == [4, 4]
    {next, _} = Program.run(next, Effect.damage("e", one))
    assert State.actor!(next, "e").hp == 3
  end

  test "hit HP-loss events name both actors and skip damage fully absorbed by Block" do
    target = Target.event(:target)

    state =
      State.new(%{
        "p" => Actor.new(:player, 12, 12),
        "e" => Actor.new(:enemy, 12, 12, block: 2)
      })
      |> Reactions.register(
        "loser",
        Trigger.new(:hit_hp_lost, Effect.gain_strength(target, Quantity.literal(:strength, 1)))
      )
      |> Reactions.register(
        "hitter",
        Trigger.new(
          :hit_hp_damage_dealt,
          Effect.gain_strength(target, Quantity.literal(:strength, 1))
        )
      )

    two = Quantity.literal(:damage, 2)
    {blocked, _} = Program.run(state, Program.hits("p", ["e"], [two]))
    assert Reactions.available(blocked) == []

    {landed, _} = Program.run(blocked, Program.hits("p", ["e"], [two]))
    assert Enum.sort(Enum.map(landed.reactions.pending, & &1.body.target)) == ["e", "p"]

    {direct, _} =
      Program.run(blocked, Effect.damage("e", two))

    assert Reactions.available(direct) == []
  end

  test "Painful Stabs gains one physical Daze for the entire attack with unblocked damage" do
    daze = Spire.Content.BoardGame.Cards.Dazed.base()
    catalog = Spire.Catalog.new([daze], %{"d1" => daze.key, "d2" => daze.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, block: 2), "e" => Actor.new(:enemy, 5, 5)})
      |> State.put_zones("p", Spire.Zones.new(supply: ["d1", "d2"]))

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", PainfulStabs.definition(), count(1))
      )

    two = Quantity.literal(:damage, 2)
    {state, _} = Program.run(state, Program.hits("e", ["p"], [two, two, two]), catalog: catalog)
    assert State.actor!(state, "p").hp == 6
    assert State.zones!(state, "p").draw == []

    state = state |> Codec.encode_state() |> Codec.decode_state()
    [reaction] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, reaction, catalog: catalog)
    assert State.zones!(next, "p").draw == ["d1"]
    assert State.zones!(next, "p").supply == ["d2"]
    assert Reactions.available(next) == []
  end

  test "Angry gains Strength for surviving hits that cost the owner HP" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 5, 5, block: 1)
      })

    power = Spire.Content.BoardGame.Powers.Angry.definition()
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(1)))
    one = Quantity.literal(:damage, 1)
    {state, _} = Program.run(state, Program.hits("p", ["e"], [one, one]))
    [reaction] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, reaction)
    assert State.actor!(next, "e").strength == 1

    lethal = Quantity.literal(:damage, 4)
    {defeated, _} = Program.run(next, Program.hits("p", ["e"], [lethal]))
    assert Reactions.available(defeated) == []
  end

  test "Curl Up blocks later hits in the same action and also responds to direct damage" do
    initial = fn ->
      state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 8, 8)})
      curl_up = Spire.Content.BoardGame.Powers.CurlUp.definition()

      {state, _} =
        PowerChange.resolve(state, PowerChange.new(:apply_power, "e", curl_up, count(1)))

      state |> Codec.encode_state() |> Codec.decode_state()
    end

    one = Quantity.literal(:damage, 1)
    {state, trace} = Program.run(initial.(), Program.hits("p", ["e"], [one, one, one]))
    assert for(%{op: :hit, hp_lost: lost} <- trace, do: lost) == [1, 0, 0]
    assert %{hp: 7, block: 0} = State.actor!(state, "e")
    assert PowerChange.sources(state, "e") == []

    {state, _} = Program.run(initial.(), Effect.damage("e", one))
    assert %{hp: 7, block: 2} = State.actor!(state, "e")
    {state, _} = Program.run(initial.(), Effect.lose_hp("e", Quantity.literal(:hp, 1)))
    assert %{hp: 7, block: 0} = State.actor!(state, "e")
    refute PowerChange.sources(state, "e") == []
  end

  test "Invincible prevents Weak and limits cumulative damage and HP loss to a party-size floor" do
    state =
      State.new(%{
        "p1" => Actor.new(:player, 10, 10),
        "p2" => Actor.new(:player, 10, 10),
        "boss" => Actor.new(:enemy, 130, 160, block: 1)
      })

    power = Spire.Content.BoardGame.Powers.InvincibleEnemy.definition(60)

    {state, _} =
      PowerChange.resolve(state, PowerChange.new(:apply_power, "boss", power, count(1)))

    state = state |> Codec.encode_state() |> Codec.decode_state()

    {state, _} = Program.run(state, Effect.apply_weak("boss", Quantity.literal(:weak, 2)))
    assert State.actor!(state, "boss").weak == 0
    {state, [damage]} = Program.run(state, Effect.damage("boss", Quantity.literal(:damage, 20)))
    assert %{hp_lost: 10, block_consumed: 1, hp_loss_prevention: %{hp_floor: 120}} = damage
    {state, _} = Program.run(state, Effect.lose_hp("boss", Quantity.literal(:hp, 30)))
    assert State.actor!(state, "boss").hp == 120

    {state, _} =
      PowerChange.resolve(state, PowerChange.new(:remove_power, "boss", power, count(1)))

    {state, _} = Program.run(state, Effect.lose_hp("boss", Quantity.literal(:hp, 30)))
    assert State.actor!(state, "boss").hp == 90
  end

  test "enemy action countdowns expire only after the owner's completed action" do
    owner = Target.relative(:self)
    strength = Effect.gain_strength(owner, Quantity.literal(:strength, 2))
    power = Spire.Power.new("countdown", [], duration: :enemy_action, expiry: strength)
    setup = PowerChange.new(:apply_power, owner, power, count(2))
    idle = Program.sequence([])
    pattern = Spire.EnemyPattern.new(script: [Spire.EnemyMove.new(idle)], setup: setup)

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 5, 5),
        "other" => Actor.new(:enemy, 5, 5)
      })
      |> State.put_zones("p", Spire.Zones.new())

    combat =
      Spire.Combat.new(state, Spire.Catalog.new([], %{}), "p", ["e", "other"], %{
        "e" => pattern,
        "other" => idle
      })

    {combat, _} = Spire.Combat.start(combat)
    {next, _} = Spire.Combat.step(combat, :end_turn)
    assert [{"countdown", %{stacks: 1}}] = PowerChange.sources(next.state, "e")
    assert State.actor!(next.state, "e").strength == 0
    next = next |> Codec.encode_combat() |> Codec.decode_combat()
    {next, _} = Spire.Combat.step(next, :end_turn)
    assert PowerChange.sources(next.state, "e") == []
    assert State.actor!(next.state, "e").strength == 2
  end

  test "enemy Intangible prevents damage and direct HP loss during its marked action" do
    power = Spire.Content.BoardGame.Powers.IntangibleEnemy.definition()
    self = Target.relative(:self)
    idle = Program.sequence([])
    mark = PowerChange.new(:apply_power, self, power, count(1))

    pattern =
      Spire.EnemyPattern.new(
        script: [
          Spire.EnemyMove.new(idle, intent: mark),
          Spire.EnemyMove.new(idle)
        ]
      )

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 5, 8)})
      |> State.put_zones("p", Spire.Zones.new())

    combat = Spire.Combat.new(state, Spire.Catalog.new([], %{}), "p", ["e"], %{"e" => pattern})
    {started, _} = Spire.Combat.start(combat)
    lose = Effect.lose_hp("e", Quantity.literal(:hp, 2))
    {held, _} = Program.run(started.state, lose)
    assert State.actor!(held, "e").hp == 5
    {held, _} = Program.run(held, Effect.damage("e", Quantity.literal(:damage, 3)))
    assert State.actor!(held, "e").hp == 5
    {next, _} = Spire.Combat.step(%{started | state: held}, :end_turn)
    {lost, _} = Program.run(next.state, lose)
    assert State.actor!(lost, "e").hp == 3
  end

  test "Shift grants Block for actual owner HP loss, including direct HP loss" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 10, 10, block: 1),
        "other" => Actor.new(:enemy, 10, 10)
      })

    power = Spire.Content.BoardGame.Powers.Shifting.definition()
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(1)))
    {state, _} = Program.run(state, Effect.damage("other", Quantity.literal(:damage, 1)))
    assert Reactions.available(state) == []
    {state, _} = Program.run(state, Effect.damage("e", Quantity.literal(:damage, 3)))
    [reaction] = Reactions.available(state)
    {state, _} = Reactions.resolve(state, reaction)
    assert State.actor!(state, "p").block == 2
    {state, _} = Program.run(state, Effect.lose_hp("e", Quantity.literal(:hp, 3)))
    [reaction] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, reaction)
    assert State.actor!(next, "p").block == 5
  end

  test "Explosive defeats its owner after the third action has resolved" do
    power = Spire.Content.BoardGame.Powers.Explosive.definition()
    {state, trace} = countdown_outcome(power, 3)
    assert State.actor!(state, "p").hp == 7
    assert State.actor!(state, "e").hp == 0

    assert Enum.map(Enum.filter(trace, &(&1.op in [:hit, :defeat_if_hp_at_most])), & &1.op) ==
             [:hit, :hit, :hit, :defeat_if_hp_at_most]
  end

  test "Fading takes four actions and expires through the same defeat path" do
    power = Spire.Content.BoardGame.Powers.Fading.definition()
    {state, _} = countdown_outcome(power, 4)
    assert State.actor!(state, "p").hp == 6
    assert PowerChange.sources(state, "e") == []
  end

  test "Beat of Death uses the player end-turn window and Block, capped at the current tier" do
    power = Spire.Content.BoardGame.Powers.BeatOfDeath.definition()

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 2),
        "boss" => Actor.new(:enemy, 20, 20)
      })

    {state, _} =
      PowerChange.resolve(state, PowerChange.new(:apply_power, "boss", power, count(6)))

    state = Reactions.record(state, Event.new(:enemy_turn_start, "boss", count(1)))
    assert Reactions.available(state) == []
    state = Reactions.record(state, Event.new(:turn_end, "p", count(1)))
    [reaction] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, reaction)
    assert %{hp: 9, block: 0} = State.actor!(next, "p")
    assert [{"BGBeatOfDeathPower", %{stacks: 3}}] = PowerChange.sources(next, "boss")
  end

  test "Curiosity reads the attacked player's Powers for every hit" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 10, 10),
        "p1" => Actor.new(:player, 20, 20, vulnerable: 1),
        "p2" => Actor.new(:player, 20, 20)
      })
      |> State.put_zones("p1", Spire.Zones.new(powers: ["a", "b"]))
      |> State.put_zones("p2", Spire.Zones.new(powers: ["c"]))

    power = Spire.Content.BoardGame.Powers.Curiosity.definition()
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(1)))
    state = state |> Codec.encode_state() |> Codec.decode_state()
    one = Quantity.literal(:damage, 1)
    {next, trace} = Program.run(state, Program.hits("e", ["p1", "p2"], [one, one]))

    assert for(%{op: :hit, target: target, amount: amount} <- trace, do: {target, amount}) ==
             [{"p1", 6}, {"p2", 2}, {"p1", 6}, {"p2", 2}]

    assert State.actor!(next, "e").strength == 0
  end

  test "a party-wide maximum reads live Powers rather than summing both players" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 10, 10),
        "p1" => Actor.new(:player, 20, 20),
        "p2" => Actor.new(:player, 20, 20)
      })
      |> State.put_zones("p1", Spire.Zones.new(powers: ["a", "b"]))
      |> State.put_zones("p2", Spire.Zones.new(powers: ["c", "d", "e"]))

    amount = Quantity.as(:strength, Quantity.shared(:max_player_powers))
    effect = Effect.gain_strength("e", amount)
    effect = effect |> Codec.encode_rule() |> Codec.decode_rule()
    {next, _} = Program.run(state, effect)
    assert State.actor!(next, "e").strength == 3
  end

  test "Champ Anger heals forty HP per player and leaves its token cleanup to the Fury action" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 3, 100, strength: 1, weak: 2),
        "p1" => Actor.new(:player, 10, 10),
        "p2" => Actor.new(:player, 10, 10)
      })

    power = Spire.Content.BoardGame.Powers.ChampAnger.definition()
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(1)))
    {next, _} = Program.run(state, Effect.lose_hp("e", Quantity.literal(:hp, 3)))
    assert %{hp: 80, strength: 1, weak: 2} = State.actor!(next, "e")
    assert next.enemy_jumps == %{"e" => 3}
  end

  test "Haste immediately heals, gains Strength and removes both debuffs without moving intent" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 3, 64, strength: 1, vulnerable: 2, weak: 2)
      })

    power = Spire.Content.BoardGame.Powers.Haste.definition(32)
    {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(1)))
    {next, [_]} = Program.run(state, Effect.damage("e", Quantity.literal(:damage, 3)))
    assert %{hp: 32, strength: 2, weak: 0, vulnerable: 0} = State.actor!(next, "e")
    assert next.enemy_jumps == %{}
    assert PowerChange.sources(next, "e") == []
  end

  test "Thievery takes available Gold on escape without producing a defeat" do
    power = Spire.Content.BoardGame.Powers.Thievery.definition()
    escape = Spire.EnemyEscape.new("e", "p") |> Codec.encode_rule() |> Codec.decode_rule()

    for gold <- [0, 1, 5] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, gold: gold),
          "e" => Actor.new(:enemy, 5, 5)
        })
        |> Reactions.register(
          "death",
          Trigger.new(:actor_defeated, Program.sequence([]), actor: "e")
        )

      {state, _} = PowerChange.resolve(state, PowerChange.new(:apply_power, "e", power, count(2)))
      {next, trace} = Program.run(state, escape)
      assert [%{op: :lose_gold, gold_lost: lost}, %{op: :enemy_escape, hp_at_escape: 5}] = trace
      assert lost == min(2, gold)
      assert State.actor!(next, "p").gold == gold - lost
      assert State.outcome(next) == :won
      assert State.observe(next).escaped == ["e"]
      assert Reactions.available(next) == []
      assert Codec.decode_state(Codec.encode_state(next)) == next
    end
  end

  defp countdown_outcome(power, rounds) do
    owner = Target.relative(:self)
    hit = Program.hits(owner, [Target.relative(:target)], [Quantity.literal(:damage, 1)])

    pattern =
      Spire.EnemyPattern.new(
        script: [Spire.EnemyMove.new(hit)],
        setup: PowerChange.new(:apply_power, owner, power, count(rounds))
      )

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 5, 5)})
      |> State.put_zones("p", Spire.Zones.new())

    initial = Spire.Combat.new(state, Spire.Catalog.new([], %{}), "p", ["e"], %{"e" => pattern})
    {started, _} = Spire.Combat.start(initial)

    {finished, trace} =
      Enum.reduce(1..rounds, {started, []}, fn _, {current, trace} ->
        {next, effects} = Spire.Combat.step(current, :end_turn)
        {next, trace ++ effects}
      end)

    assert finished.phase == :won
    {finished.state, trace}
  end

  defp count(n), do: Quantity.literal(:count, n)
end
