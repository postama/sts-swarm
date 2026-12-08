defmodule Spire.CardPlayBlockTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    ChooseCards,
    Codec,
    Combat,
    Die,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/card_play_block.json")
            |> File.read!()
            |> :json.decode()
  defp amount(n), do: Quantity.literal(:count, n)

  defp change(power, count, owner \\ "p", op \\ :apply_power),
    do: PowerChange.new(op, owner, power, amount(count))

  defp state(zones),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 20, 20)},
        42
      )
      |> State.put_zones("p", zones)

  defp card(key, cost \\ 0),
    do: Card.new(key, Quantity.literal(:energy, cost), :skill, Program.sequence([]), retain: true)

  defp combat(state, catalog) do
    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}
    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, phase: :play, turn: 1)
  end

  defp gate(options), do: Power.new("gate", [], options)

  defp resolve_all(combat) do
    case Reactions.available(combat.state) do
      [] ->
        combat

      [id | _] ->
        {next, _} = Combat.step(combat, {:reaction, id})
        resolve_all(next)
    end
  end

  test "16 Python checkpoints compare legal plays, expiry and final end-turn trigger effects" do
    for example <- @fixtures["cases"] do
      power =
        Power.new(
          "gate",
          [
            Trigger.new(
              :turn_end,
              Effect.gain_energy(
                Target.relative(:self),
                Quantity.as(:energy, Quantity.power(:stacks))
              ),
              actor: Target.relative(:self)
            )
          ],
          restriction:
            if(example["blocked"], do: Spire.PowerRestriction.block_card_play(), else: nil),
          duration: if(example["expiry"], do: :end_turn, else: :combat)
        )

      catalog = Catalog.new([card("a"), card("b", 1)], %{"a" => "a", "b" => "b"})

      {state, _} =
        Program.run(state(Zones.new(hand: ["a", "b"])), change(power, example["stacks"]))

      assert Enum.map(CardPlay.legal_actions(state, catalog, "p"), & &1.copy) ==
               example["before"]["playable"]

      state =
        Reactions.register(
          state,
          "boundary",
          Trigger.new(:enemy_turn_start, Program.sequence([]))
        )

      combat = combat(state, catalog)
      {ending, _} = Combat.step(combat, :end_turn)

      power_reaction =
        Enum.find(ending.state.reactions.pending, &String.starts_with?(&1.trigger, "@power/"))

      done =
        if power_reaction do
          {next, _} = Combat.step(ending, {:reaction, power_reaction.id})
          next
        else
          ending
        end

      expected = example["after"]
      assert (get_in(done.state.powers, ["p", "gate", :stacks]) || 0) == expected["stacks"]
      assert State.actor!(done.state, "p").energy == expected["energy"]

      # The enemy-start sentinel only pauses the combat wrapper; standalone legal plays use the same gate.
      state = %{done.state | reactions: %{done.state.reactions | pending: []}}

      assert Enum.map(CardPlay.legal_actions(state, catalog, "p"), & &1.copy) ==
               expected["playable"]

      assert Codec.decode_combat(Codec.encode_combat(done)) == done

      assert Codec.decode_rule(Codec.encode_rule(change(power, example["stacks"]))) ==
               change(power, example["stacks"])
    end
  end

  test "restriction is owner-scoped, combines across sources and disappears only when every source is removed" do
    power = gate(restriction: Spire.PowerRestriction.block_card_play())
    other = %{power | key: "other"}
    catalog = Catalog.new([card("a")], %{"a" => "a"})
    initial = state(Zones.new(hand: ["a"]))
    {enemy_only, _} = Program.run(initial, change(power, 1, "e"))
    assert CardPlay.legal_actions(enemy_only, catalog, "p") == [Action.play_card("a")]
    {blocked, _} = Program.run(enemy_only, Program.sequence([change(power, 1), change(other, 2)]))
    {partial, _} = Program.run(blocked, change(power, 1, "p", :remove_power))
    assert CardPlay.legal_actions(partial, catalog, "p") == []

    assert_raise ArgumentError, fn ->
      CardPlay.play(partial, catalog, "p", Action.play_card("a"))
    end

    assert_raise ArgumentError, fn ->
      CardPlay.preview(partial, catalog, "p", Action.play_card("a"))
    end

    {free, _} = Program.run(partial, change(other, 2, "p", :remove_power))
    assert CardPlay.legal_actions(free, catalog, "p") == [Action.play_card("a")]
    assert Power.mechanics(power) == Power.mechanics(%{power | key: "renamed"})
  end

  test "a restriction applied during a card permits its pending selection, continuation and reactions to finish" do
    own = Target.relative(:self)
    power = gate(restriction: Spire.PowerRestriction.block_card_play(), duration: :end_turn)

    body =
      Program.sequence([
        PowerChange.new(:apply_power, own, power, amount(1)),
        ChooseCards.new(
          own,
          :hand,
          amount(1),
          amount(1),
          CardMove.new(own, CardRef.relative(:chosen), :hand, :exhaust)
        ),
        Effect.gain_block(own, Quantity.literal(:block, 3))
      ])

    c = Card.new("stop", Quantity.literal(:energy, 1), :skill, body)
    catalog = Catalog.new([c, card("a")], %{"stop" => "stop", "a" => "a"})
    initial = state(Zones.new(hand: ["stop", "a"]))

    initial =
      Reactions.register(
        initial,
        "after-card",
        Trigger.new(
          :card_played,
          Effect.gain_block("p", Quantity.literal(:block, 2))
        )
      )

    combat = combat(initial, catalog)
    {waiting, _} = Combat.step(combat, {:play, Action.play_card("stop")})
    assert Combat.legal_actions(waiting) == [{:choose_cards, ["a"]}]
    waiting = Codec.decode_combat(Codec.encode_combat(waiting))
    {chosen, _} = Combat.step(waiting, {:choose_cards, ["a"]})
    done = resolve_all(chosen)
    assert State.actor!(done.state, "p").block == 5
    assert State.actor!(done.state, "p").energy == 1
    assert State.zones!(done.state, "p").playing == []
    assert State.zones!(done.state, "p").exhaust == ["a"]
    assert State.zones!(done.state, "p").discard == ["stop"]
    assert Combat.legal_actions(done) == [:end_turn]
  end

  test "temporary Powers survive queued end-turn choices then expire before discard; persistent Powers remain" do
    temporary =
      Power.new(
        "temporary",
        [
          Trigger.new(
            :turn_end,
            ChooseCards.new(
              Target.relative(:self),
              :hand,
              amount(1),
              amount(1),
              CardMove.new(Target.relative(:self), CardRef.relative(:chosen), :hand, :exhaust)
            )
          )
        ],
        restriction: Spire.PowerRestriction.block_card_play(),
        duration: :end_turn
      )

    persistent =
      Power.new("persistent", [], restriction: Spire.PowerRestriction.block_card_play())

    catalog = Catalog.new([card("idle")], %{"a" => "idle", "b" => "idle"})

    {state, _} =
      Program.run(
        state(Zones.new(hand: ["a", "b"])),
        Program.sequence([
          change(temporary, 2),
          change(persistent, 1)
        ])
      )

    combat = combat(state, catalog)
    {ending, _} = Combat.step(combat, :end_turn)
    [id] = Reactions.available(ending.state)
    {choosing, _} = Combat.step(ending, {:reaction, id})
    assert get_in(choosing.state.powers, ["p", "temporary", :stacks]) == 2
    assert Combat.legal_actions(choosing) == [{:choose_cards, ["a"]}, {:choose_cards, ["b"]}]
    choosing = Codec.decode_combat(Codec.encode_combat(choosing))
    preview = Combat.preview(choosing, {:choose_cards, ["a"]})
    {done, trace} = Combat.step(choosing, {:choose_cards, ["a"]})
    # The retained survivor allows the wrapper to advance to an unknown next draw.
    assert preview.status == :requires_chance
    refute Map.has_key?(Map.get(done.state.powers, "p", %{}), "temporary")
    assert get_in(done.state.powers, ["p", "persistent", :stacks]) == 1

    assert Enum.any?(
             trace,
             &match?(%{op: :remove_power, reason: :end_turn_expiry, before_stacks: 2}, &1)
           )
  end

  test "restriction and duration policies are strict serialized definition semantics" do
    power = gate(restriction: Spire.PowerRestriction.block_card_play(), duration: :end_turn)

    for options <- [[restriction: 1], [duration: :turn_end]] do
      assert_raise ArgumentError, fn -> gate(options) end
    end

    document = change(power, 1) |> Codec.encode_rule() |> :json.decode()

    for field <- ["restriction", "duration"] do
      bad = update_in(document, ["payload", "power"], &Map.delete(&1, field))

      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    {state, _} = Program.run(state(Zones.new()), change(power, 1))
    assert State.observe(state).powers["p"]["gate"].definition.restriction
    assert State.observe(state).powers["p"]["gate"].definition.duration == :end_turn
    tampered = put_in(state.powers["p"]["gate"].definition.restriction, 1)
    assert_raise ArgumentError, fn -> PowerChange.validate_state!(tampered) end
  end
end
