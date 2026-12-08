defmodule Spire.OrbsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Choices, Codec, Combat, Orbs, Program, Quantity, State, Zones}

  defp state(orbs, slots \\ 3) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, orbs: orbs, orb_slots: slots),
      "a" => Actor.new(:enemy, 10, 10, block: 1, vulnerable: 1),
      "b" => Actor.new(:enemy, 10, 10)
    })
    |> State.put_zones("p", Zones.new(powers: ["power"]))
  end

  test "Evoke removes one selected Orb and chooses a target independently for each repetition" do
    initial = state([:lightning, :dark])
    rule = Orbs.evoke("p", Quantity.literal(:count, 2))
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    {choose_orb, _} = Program.run(initial, rule)
    assert choose_orb.pending_choice.candidates == [0, 1]
    assert Codec.decode_state(Codec.encode_state(choose_orb)) == choose_orb

    {first, _} = Choices.resolve(choose_orb, 0)
    assert State.actor!(first, "p").orbs == [:lightning]
    {second, _} = Choices.resolve(first, "a")
    {done, _} = Choices.resolve(second, "b")
    assert State.actor!(done, "a").hp == 7
    assert State.actor!(done, "a").vulnerable == 1
    assert State.actor!(done, "b").hp == 6
    assert done.pending_choice == nil
  end

  test "empty and zero-count Evokes are no-ops, and Frost grants ordinary Block" do
    for {orbs, times} <- [{[], 2}, {[:frost], 0}, {[:frost], 2}] do
      initial = state(orbs)
      {done, _} = Program.run(initial, Orbs.evoke("p", Quantity.literal(:count, times)))
      expected = if orbs == [:frost] and times == 2, do: 2, else: 0
      assert State.actor!(done, "p").block == expected
      assert done.pending_choice == nil
    end
  end

  test "a full board makes a new Evoke choice for every Channel and places after the effect" do
    initial = state([:dark, :frost], 2)
    rule = Orbs.channel("p", :lightning, Quantity.literal(:count, 2))
    {first, _} = Program.run(initial, rule)
    {targeting, _} = Choices.resolve(first, 0)
    assert State.actor!(targeting, "p").orbs == [:frost]

    {second, _} = Choices.resolve(targeting, "b")
    assert State.actor!(second, "p").orbs == [:frost, :lightning]

    {done, _} = Choices.resolve(second, 0)
    assert State.actor!(done, "p").orbs == [:lightning, :lightning]
    assert State.actor!(done, "p").block == 1
    assert State.actor!(done, "b").hp == 6
  end

  test "a full board evokes before checking the exhausted supply" do
    for {type, limit} <- Orbs.supply() do
      full = state(List.duplicate(type, limit), limit)
      {pending, trace} = Program.run(full, Orbs.channel("p", type))

      {done, rest} =
        if pending.pending_choice, do: Choices.resolve(pending, "a"), else: {pending, []}

      assert State.actor!(done, "p").orbs == List.duplicate(type, limit)
      assert Enum.any?(trace ++ rest, &match?(%{op: :channel_orb, placed: true}, &1))
      assert Enum.any?(trace ++ rest, &match?(%{op: :orb_evoke}, &1))

      open = state(List.duplicate(type, limit), limit + 1)
      assert {^open, []} = Program.run(open, Orbs.channel("p", type))

      shared =
        State.new(Map.put(open.actors, "ally", Actor.new(:player, 8, 8, orb_slots: 2)))
        |> State.put_zones("ally", Zones.new())

      assert {^shared, []} = Program.run(shared, Orbs.channel("ally", type))
    end
  end

  test "turn-end Frost and Lightning queue separately, and Dark has no passive" do
    state = state([:dark, :frost, :lightning]) |> State.put_zones("p", Zones.new())
    state = %{state | die: %Spire.Die{initial: 3, face: 3, locked: true}}
    idle = Program.sequence([])

    combat =
      Combat.new(state, Catalog.new([], %{}), "p", ["a", "b"], %{"a" => idle, "b" => idle},
        phase: :play,
        turn: 1
      )

    {ending, _} = Combat.step(combat, :end_turn)
    assert length(ending.state.reactions.pending) == 2
    assert Codec.decode_combat(Codec.encode_combat(ending)) == ending

    [frost, lightning] = Spire.Reactions.available(ending.state)
    {blocked, _} = Combat.step(ending, {:reaction, frost})
    assert State.actor!(blocked.state, "p").block == 1
    {targeting, _} = Combat.step(blocked, {:reaction, lightning})
    assert targeting.state.pending_choice.candidates == ["a", "b"]
    {next, _} = Combat.step(targeting, {:choose_enemy, "b"})
    assert State.actor!(next.state, "p").orbs == [:dark, :frost, :lightning]
    assert State.actor!(next.state, "b").hp == 9
  end

  test "Orb counts preserve multiplicity, type and distinct types" do
    initial = state([:lightning, :frost, :lightning])

    for {resource, count} <- [
          orb_count: 3,
          lightning_count: 2,
          frost_count: 1,
          dark_count: 0,
          orb_type_count: 2
        ] do
      quantity = Quantity.resource("p", resource)
      assert Quantity.evaluate(quantity, initial) == count
    end
  end

  test "Orb boards initialize capacity without scheduling a starting Orb" do
    for {board, slots} <- [{:defect, 3}, {:prismatic, 2}] do
      initial = state([]) |> State.put_actor("p", Actor.new(:player, 10, 10, orb_board: board))
      initial = State.put_zones(initial, "p", Zones.new())
      idle = Program.sequence([])

      combat =
        Combat.new(initial, Catalog.new([], %{}), "p", ["a", "b"], %{"a" => idle, "b" => idle})

      {started, _} = Combat.start(combat)
      assert State.actor!(started.state, "p").orbs == []
      assert State.actor!(started.state, "p").orb_slots == slots

      assert Combat.legal_actions(started) == [:end_turn]

      {expanded, _} =
        Program.run(started.state, Orbs.gain_slots("p", Quantity.literal(:count, 2)))

      assert State.actor!(expanded, "p").orb_slots == slots + 2
      assert State.actor!(expanded, "p").orbs == []
      assert Codec.decode_state(Codec.encode_state(expanded)) == expanded
      assert State.actor!(Orbs.finish(expanded, "p"), "p").orb_slots == slots
    end
  end

  test "removing all Orbs yields no effect while evoking all resolves each Orb" do
    initial = state([:dark, :frost, :lightning])
    {removed, _} = Program.run(initial, Orbs.remove_all("p"))
    assert State.actor!(removed, "p").orbs == []
    assert State.actor!(removed, "p").block == 0

    {first, _} = Program.run(initial, Orbs.evoke_all("p"))
    {target, _} = Choices.resolve(first, 0)
    {second, _} = Choices.resolve(target, "b")
    {target, _} = Choices.resolve(second, 1)
    {done, _} = Choices.resolve(target, "a")
    assert State.actor!(done, "p").orbs == []
    assert State.actor!(done, "p").block == 1
    assert State.actor!(done, "a").hp == 9
    assert State.actor!(done, "b").hp == 6
  end

  test "removing an Orb leaves one queued passive for each remaining same-type Orb" do
    initial = state([:frost, :frost])
    event = Spire.Event.new(:turn_end, "p", Quantity.literal(:count, 1))
    queued = initial |> Orbs.queue_passives("p") |> Spire.Reactions.record(event)
    assert length(Spire.Reactions.available(queued)) == 2
    remove = Orbs.new(:remove_orb, "p", :frost, Quantity.literal(:count, 1))
    {state, _} = Program.run(queued, remove)
    assert [id] = Spire.Reactions.available(state)
    {state, _} = Spire.Reactions.resolve(state, id)
    assert State.actor!(state, "p").block == 1
  end

  test "recursion re-Channels after its damage target and a repeated passive keeps the Orb" do
    initial = state([:dark, :frost])
    {selection, _} = Program.run(initial, Orbs.recurse("p"))
    {target, _} = Choices.resolve(selection, 0)
    assert State.actor!(target, "p").orbs == [:frost]
    {recursed, _} = Choices.resolve(target, "b")
    assert State.actor!(recursed, "p").orbs == [:dark, :frost]
    assert State.actor!(recursed, "b").hp == 6

    {looped, _} = Program.run(recursed, Orbs.repeat_passive("p", Quantity.literal(:count, 2)))
    assert State.actor!(looped, "p").block == 2
    assert State.actor!(looped, "p").orbs == [:dark, :frost]
  end

  test "Power modifiers compose with base Orb quantities and preserve independent row choices" do
    alias Spire.{EnemyLayout, OrbModifier, Power, PowerChange}

    owner = "p"
    initial = state([:dark, :lightning]) |> EnemyLayout.put_row("b", 1)

    power =
      Power.new("renamed", [],
        orb_modifiers: [
          OrbModifier.bonus(:all, :evoke, Quantity.power(:stacks)),
          OrbModifier.bonus(:dark, :evoke, Quantity.literal(:count, 1)),
          OrbModifier.chosen_row(:lightning)
        ]
      )

    install = PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, 2))
    assert Codec.decode_rule(Codec.encode_rule(install)) == install
    {powered, _} = Program.run(initial, install)

    {select, _} = Program.run(powered, Orbs.evoke(owner, Quantity.literal(:count, 2)))
    {row1, _} = Choices.resolve(select, 1)
    assert row1.pending_choice.spec.scope == :enemy_row
    {row2, _} = Choices.resolve(row1, "a")
    {done, _} = Choices.resolve(row2, "b")
    assert State.actor!(done, "a").hp == 7
    assert State.actor!(done, "b").hp == 6

    {target, _} = Program.run(done, Orbs.evoke(owner, Quantity.literal(:count, 1)))
    assert target.pending_choice.spec.scope == :enemy
    {dark, _} = Choices.resolve(target, "a")
    assert State.actor!(dark, "a").hp == 0
  end

  test "Orb observations leave no rule or public quantity implicit in display names" do
    initial = state([:lightning, :dark, :lightning])
    visible = State.observe(initial)
    assert visible.actors["p"].orbs == [:dark, :lightning, :lightning]
    assert visible.orb_rules.supply.lightning == %{capacity: 6, remaining: 4}
    assert visible.orb_rules.effects.dark.end_turn == nil
    assert visible.orb_rules.effects.dark.evoke.amount.unit == :damage
    assert visible.orb_rules.effects.frost.evoke.amount == %{op: :literal, unit: :block, value: 1}
    refute Map.has_key?(visible, :rng)
  end

  test "a native Zap preview, Orb choice, Evoke target, and terminal passive replay exactly" do
    alias Spire.{Action, Die, RNG}
    alias Spire.Content.BoardGame.Cards

    zap = Cards.Zap.base()

    catalog =
      Catalog.new([zap], %{"play" => zap.key, "private-a" => zap.key, "private-b" => zap.key})

    current =
      State.new(%{
        "p" =>
          Actor.new(:player, 10, 10,
            orb_board: :defect,
            orbs: [:lightning, :dark, :frost],
            energy: 3
          ),
        "a" => Actor.new(:enemy, 3, 3),
        "b" => Actor.new(:enemy, 1, 1)
      })
      |> Map.put(:die, %Die{face: 1, initial: 1, locked: true})
      |> State.put_zones("p", Zones.new(hand: ["play"], draw: ["private-a", "private-b"]))

    idle = Program.sequence([])

    combat =
      Combat.new(current, catalog, "p", ["a", "b"], %{"a" => idle, "b" => idle},
        phase: :play,
        turn: 1
      )

    action = {:play, Action.play_card("play")}
    preview = Combat.preview(combat, action)
    assert preview.status == :requires_choice

    changed_private =
      combat.state
      |> Map.put(:rng, RNG.new(99))
      |> State.put_zones("p", Zones.new(hand: ["play"], draw: ["private-b", "private-a"]))

    assert Combat.preview(%{combat | state: changed_private}, action) == preview

    {selection, trace} = Combat.step(combat, action)
    assert Combat.observe(selection) == preview.observation
    assert trace == preview.trace
    assert Codec.decode_combat(Codec.encode_combat(selection)) == selection

    assert Combat.legal_actions(selection) == [
             {:choose_option, 0},
             {:choose_option, 1},
             {:choose_option, 2}
           ]

    {target, _} = Combat.step(selection, {:choose_option, 0})
    assert Combat.legal_actions(target) == [{:choose_enemy, "a"}, {:choose_enemy, "b"}]
    assert Codec.decode_combat(Codec.encode_combat(target)) == target
    {ok, _} = Combat.step(target, {:choose_enemy, "a"})
    assert State.actor!(ok.state, "p").orbs == [:frost, :lightning, :lightning]
    assert State.zones!(ok.state, "p").discard == ["play"]

    {ending, _} = Combat.step(ok, :end_turn)
    [_, lightning | _] = Combat.legal_actions(ending)
    {won, _} = Combat.step(ending, lightning)
    assert won.phase == :won
    assert Combat.legal_actions(won) == []
    assert State.actor!(won.state, "p").orbs == []
  end
end
