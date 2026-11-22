defmodule Spire.ShivsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Choices,
    Codec,
    Combat,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Shivs,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.TimeWarp
  @fixtures __DIR__ |> Path.join("fixtures/shivs.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)
  defp empty, do: Program.sequence([])

  defp build(initial \\ 0, options \\ []) do
    cards =
      Keyword.get(options, :cards, [
        Card.new("idle", Quantity.literal(:energy, 0), :skill, empty())
      ])

    copies = Keyword.get(options, :copies, %{"held" => "idle", "old" => "idle"})
    catalog = Catalog.new(cards, copies)
    enemies = Keyword.get(options, :enemies, %{"e" => Actor.new(:enemy, 100, 100)})

    actors =
      Map.put(
        enemies,
        "p",
        Actor.new(:player, 10, 10,
          strength: Keyword.get(options, :strength, 0),
          weak: Keyword.get(options, :weak, 0)
        )
      )

    state =
      State.new(actors, Keyword.get(options, :seed, 42))
      |> State.put_zones(
        "p",
        Keyword.get(options, :zones, Zones.new(hand: ["held"], discard: ["old"]))
      )
      |> Shivs.put("p", initial)

    state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}

    Combat.new(
      state,
      catalog,
      "p",
      Enum.sort(Map.keys(enemies)),
      Map.new(enemies, fn {id, _} -> {id, empty()} end),
      phase: :play,
      turn: 1
    )
  end

  defp assert_snapshot(combat, expected) do
    state = combat.state

    excess =
      case state.pending_choice do
        %{spec: %Shivs{op: :shiv_overflow, count: amount}} -> Quantity.evaluate(amount, state)
        nil -> 0
      end

    assert Shivs.count(state, "p") == expected["stored"]
    assert excess == expected["excess"]
    actions = Combat.legal_actions(combat)

    assert ({:use_shiv, "e"} in actions or {:choose_shiv_overflow, ["e"]} in actions) ==
             expected["can_use"]

    assert {:choose_shiv_overflow, []} in actions == expected["can_skip"]
    enemy = State.actor!(state, "e")
    player = State.actor!(state, "p")

    assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"]}

    assert {TurnStats.get(state, "p").cards_played, TurnStats.get(state, "p").attacks_played} ==
             {expected["cards"], expected["attacks"]}

    assert State.zones!(state, "p").hand == expected["hand"]
    assert State.zones!(state, "p").discard == expected["discard"]
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "72 Python gain, overflow and stored-use sequences compare actions and resource outcomes" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      combat =
        build(example["initial"],
          strength: 2,
          weak: 1,
          seed: example["seed"],
          enemies: %{"e" => Actor.new(:enemy, 100, 100, block: 3, vulnerable: 1)}
        )

      state = %{
        combat.state
        | turn_stats: %{"p" => TurnStats.new(cards_played: 2, attacks_played: 1)}
      }

      rule = Shivs.gain("p", count(example["gain"]))
      {state, _} = Program.run(state, rule, combat: true)
      combat = %{combat | state: state}
      assert_snapshot(combat, example["after_gain"])

      Enum.reduce(example["steps"], combat, fn step, current ->
        action =
          if current.state.pending_choice,
            do: {:choose_shiv_overflow, if(step["action"] == "use", do: ["e"], else: [])},
            else: {:use_shiv, "e"}

        assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
        preview = Combat.preview(current, action)
        {next, trace} = Combat.step(current, action)
        expected = %{observation: Combat.observe(next), trace: trace}

        expected =
          if next.state.pending_choice,
            do: Map.put(expected, :status, :requires_choice),
            else: expected

        assert preview == expected
        assert_snapshot(next, step["after"])
        next
      end)
    end
  end

  test "overflow interrupts printed continuation and physical card cleanup until each decision" do
    assert @fixtures["printed_continuation_example"] == %{
             "python_block" => 2,
             "python_cards" => 1,
             "python_shivs" => 7
           }

    card =
      Card.new(
        "producer",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Shivs.gain(Target.relative(:self), count(3)),
          Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))
        ])
      )

    combat =
      build(4, cards: [card], copies: %{"held" => "producer"}, zones: Zones.new(hand: ["held"]))

    {waiting, _} = Combat.step(combat, {:play, Action.play_card("held")})
    assert State.actor!(waiting.state, "p").block == 0
    assert Shivs.count(waiting.state, "p") == 5
    assert State.zones!(waiting.state, "p").playing == ["held"]

    assert Combat.legal_actions(waiting) == [
             {:choose_shiv_overflow, []},
             {:choose_shiv_overflow, ["e"]}
           ]

    assert_raise ArgumentError, fn -> Combat.step(waiting, :end_turn) end
    {waiting, _} = Combat.step(waiting, {:choose_shiv_overflow, ["e"]})
    assert State.actor!(waiting.state, "p").block == 0
    assert TurnStats.get(waiting.state, "p").cards_played == 0
    {done, _} = Combat.step(waiting, {:choose_shiv_overflow, []})
    assert done.state.pending_choice == nil
    assert State.actor!(done.state, "p").block == 2
    assert State.actor!(done.state, "e").hp == 99
    assert Shivs.count(done.state, "p") == 5
    assert State.zones!(done.state, "p").discard == ["held"]
    assert TurnStats.get(done.state, "p").cards_played == 1
    assert TurnStats.get(done.state, "p").attacks_played == 1
  end

  test "overflow targets refresh after a kill and lethal completion cancels excess and printed text" do
    card =
      Card.new(
        "producer",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Shivs.gain(Target.relative(:self), count(5)),
          Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))
        ])
      )

    combat =
      build(5,
        cards: [card],
        copies: %{"held" => "producer"},
        zones: Zones.new(hand: ["held"]),
        enemies: %{"a" => Actor.new(:enemy, 1, 1), "b" => Actor.new(:enemy, 2, 2)}
      )

    {waiting, _} = Combat.step(combat, {:play, Action.play_card("held")})
    {waiting, _} = Combat.step(waiting, {:choose_shiv_overflow, ["a"]})
    assert Choices.available(waiting.state) == [[], ["b"]]
    {waiting, _} = Combat.step(waiting, {:choose_shiv_overflow, ["b"]})
    preview = Combat.preview(waiting, {:choose_shiv_overflow, ["b"]})
    {won, trace} = Combat.step(waiting, {:choose_shiv_overflow, ["b"]})
    assert preview == %{observation: Combat.observe(won), trace: trace}
    assert won.phase == :won
    assert won.state.pending_choice == nil
    assert Shivs.count(won.state, "p") == 0
    assert State.actor!(won.state, "p").block == 0
    assert State.zones!(won.state, "p").discard == ["held"]
    assert TurnStats.get(won.state, "p").cards_played == 1
    assert TurnStats.get(won.state, "p").attacks_played == 3
  end

  test "stored tokens survive turn boundaries and cannot be used during discard" do
    combat = build(2)
    {ending, _} = Combat.step(combat, :end_turn)
    assert ending.phase == :discard
    refute {:use_shiv, "e"} in Combat.legal_actions(ending)
    assert_raise ArgumentError, fn -> Combat.step(ending, {:use_shiv, "e"}) end
    {next, _} = Combat.step(ending, {:discard, "held"})
    assert next.turn == 2
    assert next.phase == :play
    assert Shivs.count(next.state, "p") == 2
    assert {:use_shiv, "e"} in Combat.legal_actions(next)
  end

  test "Shivs remain usable with zero Time Warp allowance and a card-only blocking Power" do
    combat = build(2)

    {state, _} =
      Program.run(
        combat.state,
        PowerChange.new(:apply_power, "p", TimeWarp.definition(), count(1))
      )

    {combat, _} = Combat.step(%{combat | state: state}, {:play, Action.play_card("held")})

    {state, _} =
      Program.run(
        combat.state,
        PowerChange.new(
          :apply_power,
          "p",
          Power.new("gate", [], restriction: Spire.PowerRestriction.block_card_play()),
          count(1)
        )
      )

    combat = %{combat | state: state}
    assert Combat.legal_actions(combat) == [{:use_shiv, "e"}, :end_turn]
    {next, _} = Combat.step(combat, {:use_shiv, "e"})
    assert Shivs.count(next.state, "p") == 1
    assert next.state.powers["p"]["BGTimeWarpPower"].stacks == 0
    assert TurnStats.get(next.state, "p").cards_played == 1
    assert TurnStats.get(next.state, "p").attacks_played == 1
  end

  test "Attack abilities queue before any later player action and card-only abilities do not" do
    combat = build(2)

    state =
      combat.state
      |> Reactions.register(
        "attack",
        Trigger.new(:attack_played, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )
      |> Reactions.register(
        "card",
        Trigger.new(:card_played, Effect.lose_hp("p", Quantity.literal(:hp, 9)))
      )

    {waiting, _} = Combat.step(%{combat | state: state}, {:use_shiv, "e"})
    [{:reaction, id}] = Combat.legal_actions(waiting)
    {done, _} = Combat.step(waiting, {:reaction, id})
    assert State.actor!(done.state, "p").block == 1
    assert State.actor!(done.state, "p").hp == 10
    assert {:use_shiv, "e"} in Combat.legal_actions(done)
  end

  test "pools start at zero, stay owner-scoped and remain readable as typed quantities" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 10, 10)
      })

    assert state.shivs == %{"p" => 0, "q" => 0}
    {state, _} = Program.run(state, Shivs.gain("q", count(3)))
    assert state.shivs == %{"p" => 0, "q" => 3}
    assert Quantity.evaluate(Quantity.resource("q", :shivs), state) == 3
    rule = Shivs.gain("p", Quantity.resource("q", :shivs))
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {state, _} = Program.run(state, rule)
    assert state.shivs == %{"p" => 3, "q" => 3}
    assert State.observe(state).shivs == state.shivs
    assert_raise ArgumentError, fn -> Shivs.count(state, "e") end
  end

  test "empty pools, dead targets, invalid pool snapshots and fabricated overflow snapshots are rejected" do
    combat = build()
    refute {:use_shiv, "e"} in Combat.legal_actions(combat)
    assert_raise ArgumentError, fn -> Combat.step(combat, {:use_shiv, "e"}) end
    assert_raise ArgumentError, fn -> Program.run(combat.state, Shivs.use("p", "e")) end
    assert_raise ArgumentError, fn -> Shivs.use("p", nil) end
    assert_raise ArgumentError, fn -> Program.run(combat.state, Shivs.overflow("p", 1)) end
    dead = State.put_actor(combat.state, "e", Actor.new(:enemy, 0, 100)) |> Shivs.put("p", 1)
    assert_raise ArgumentError, fn -> Program.run(dead, Shivs.use("p", "e")) end
    document = Codec.encode_state(combat.state) |> :json.decode()

    for pools <- [%{}, %{"p" => 6}, %{"p" => -1}, %{"p" => 1.0}, %{"p" => 0, "e" => 0}] do
      bad = put_in(document, ["payload", "shivs"], pools)

      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    {waiting, _} = Program.run(combat.state, Shivs.gain("p", count(6)))
    document = Codec.encode_state(waiting) |> :json.decode()

    for bad <- [
          put_in(document, ["payload", "shivs", "p"], 4),
          put_in(document, ["payload", "pending_choice", "candidates"], ["missing"]),
          put_in(document, ["payload", "pending_choice", "spec", "count", "value"], 0)
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end
  end

  test "serialized overflow decisions execute identically on independent workers" do
    combat = build(5)
    {state, _} = Program.run(combat.state, Shivs.gain("p", count(2)))
    combat = %{combat | state: state}
    encoded = Codec.encode_combat(combat)
    action = Codec.encode_combat_action({:choose_shiv_overflow, ["e"]})
    expected = Combat.step(combat, {:choose_shiv_overflow, ["e"]})

    tasks =
      for _ <- 1..4,
          do:
            Task.async(fn ->
              Combat.step(Codec.decode_combat(encoded), Codec.decode_combat_action(action))
            end)

    assert Enum.all?(Task.await_many(tasks), &(&1 == expected))
  end

  test "combat loss also clears stored tokens" do
    combat = build(3, copies: %{}, zones: Zones.new())

    lethal =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 10)
      ])

    combat =
      Combat.new(combat.state, combat.catalog, "p", ["e"], %{"e" => lethal},
        phase: :play,
        turn: 1
      )

    preview = Combat.preview(combat, :end_turn)
    {lost, trace} = Combat.step(combat, :end_turn)
    assert lost.phase == :lost
    assert lost.state.shivs == %{"p" => 0}
    assert preview == %{observation: Combat.observe(lost), trace: trace}
    assert Codec.decode_combat(Codec.encode_combat(lost)) == lost
  end

  test "Shiv mechanics keep typed costs, capacity and hit structure, with strict worker decoding" do
    for rule <- [
          Shivs.gain("p", count(2)),
          Shivs.overflow("p", 2),
          Shivs.use("p", "e"),
          Shivs.use_excess("p", "e")
        ] do
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    end

    use = Program.mechanics(Shivs.use("p", "e"))
    assert use.tokens_spent == %{op: :literal, unit: :count, value: 1}
    assert use.attack.card_plays.value == 0
    assert use.attack.attack_plays.value == 1
    assert use.bonus_damage == %{op: :literal, unit: :damage, value: 0}
    assert hd(use.attack.body.amounts).op == :add
    document = Codec.encode_rule(Shivs.use("p", "e")) |> :json.decode()

    for bad <- [
          put_in(document, ["payload", "tokens_spent", "value"], 0),
          put_in(document, ["payload", "attack", "body", "count", "value"], 2)
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    gain = Codec.encode_rule(Shivs.gain("p", count(2))) |> :json.decode()
    bad = put_in(gain, ["payload", "capacity", "value"], 6)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    condition = Spire.Condition.compare(:gte, Quantity.resource("p", :shivs), count(1))
    control = Spire.DieControl.new(:reroll, condition: condition)
    assert Codec.decode_die_control(Codec.encode_die_control(control)) == control
  end
end
