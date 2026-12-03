defmodule Spire.CombatTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/combat.json") |> File.read!() |> :json.decode()

  defp build(seed \\ 0, hp \\ 10) do
    own = Target.relative(:self)
    target = Target.relative(:target)
    energy = Quantity.literal(:energy, 1)

    cards = [
      Card.new(
        "hit",
        energy,
        :attack,
        Program.hits(own, [target], [Quantity.literal(:damage, 2)]),
        target: :enemy
      ),
      Card.new("block", energy, :skill, Effect.gain_block(own, Quantity.literal(:block, 2))),
      Card.new("draw", energy, :skill, Effect.draw(own, Quantity.literal(:count, 1))),
      Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([])),
      Card.new("locked", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
        playable: false
      ),
      Card.new("heal", energy, :skill, Effect.heal(own, Quantity.literal(:hp, 1)))
    ]

    deck = ["hit", "block", "draw", "idle", "locked", "heal"]
    catalog = Catalog.new(cards, Map.new(deck, &{&1, &1}))

    state =
      State.new(
        %{"player" => Actor.new(:player, hp, 10), "enemy" => Actor.new(:enemy, 12, 12)},
        seed
      )
      |> State.put_zones("player", Zones.new(draw: deck))

    Combat.new(
      state,
      catalog,
      "player",
      ["enemy"],
      %{"enemy" => Program.hits(own, [target], [Quantity.literal(:damage, 2)])},
      hand_size: 3
    )
  end

  test "victory opens one combat-end reaction window before terminal cleanup" do
    combat = build(0, 5)
    state = State.put_actor(combat.state, "enemy", Actor.new(:enemy, 2, 12))
    state = State.put_actor(state, "player", Actor.new(:player, 5, 10, energy: 3))
    state = State.put_zones(state, "player", Zones.new(hand: ["hit"]))
    state = %{state | die: %Spire.Die{initial: 1, face: 1, locked: true}}

    heal =
      Spire.ChooseOption.new("player", [
        Effect.heal("player", Quantity.literal(:hp, 2)),
        Effect.heal("player", Quantity.literal(:hp, 3))
      ])

    ability = Spire.Power.new("victory-heal", [Trigger.new(:combat_end, heal)])
    {state, _} = Spire.PowerChange.install_item(state, "player", :relic, "victory-heal", ability)

    combat =
      Combat.new(state, combat.catalog, combat.player, combat.enemy_order, combat.enemy_rules,
        phase: :play,
        turn: 1
      )

    attack = {:play, Action.play_card("hit", "enemy")}
    preview = Combat.preview(combat, attack)
    {ending, trace} = Combat.step(combat, attack)
    assert ending.phase == :combat_end
    assert Enum.count(trace, &(&1.op == :combat_end)) == 1
    assert Combat.observe(ending) == preview.observation
    assert Codec.decode_combat(Codec.encode_combat(ending)) == ending

    [reaction] = Combat.legal_actions(ending)
    {choosing, _} = Combat.step(ending, reaction)
    action = {:choose_option, 1}
    preview = Combat.preview(choosing, action)
    {won, trace} = Combat.step(choosing, action)
    assert won.phase == :won
    assert State.actor!(won.state, "player").hp == 8
    assert Map.values(won.state.reactions.combat_uses) == [1]
    assert Combat.legal_actions(won) == []
    assert Combat.observe(won) == preview.observation
    refute Enum.any?(trace, &(&1.op == :combat_end))
  end

  defp canonical_action({:play, action}),
    do: %{"op" => "play", "copy" => action.copy, "target" => action.target || :null}

  defp canonical_action(:end_turn), do: %{"op" => "end_turn"}

  defp action(%{"op" => "play"} = choice),
    do:
      {:play,
       Action.play_card(
         choice["copy"],
         if(choice["target"] == :null, do: nil, else: choice["target"])
       )}

  defp action(%{"op" => "end_turn"}), do: :end_turn

  defp finish_discards(combat) do
    case Combat.legal_actions(combat) do
      [{:discard, _} = action | _] ->
        {combat, _} = Combat.step(combat, action)
        finish_discards(combat)

      _ ->
        combat
    end
  end

  defp assert_snapshot(combat, expected) do
    player = State.actor!(combat.state, "player")
    enemy = State.actor!(combat.state, "enemy")
    zones = State.zones!(combat.state, "player")

    assert {player.hp, player.block, player.energy, enemy.hp, enemy.block} ==
             {expected["hp"], expected["block"], expected["energy"], expected["enemy_hp"],
              expected["enemy_block"]}

    assert combat.turn == expected["turn"]

    assert Quantity.evaluate(Quantity.combat_stat("player", :rounds_started), combat.state) ==
             expected["turn"]

    assert combat.state.rng.state == expected["rng_state"]
    assert combat.state.die.face == expected["die_face"]
    assert combat.state.die.locked == expected["die_locked"]

    for field <- [:hand, :draw, :discard, :exhaust, :powers],
        do: assert(Map.fetch!(zones, field) == expected[Atom.to_string(field)])

    assert zones.playing == []

    winner =
      case State.outcome(combat.state) do
        :ongoing -> :null
        :won -> "player"
        :lost -> "enemy"
      end

    assert winner == expected["winner"]
    assert Enum.map(Combat.legal_actions(combat), &canonical_action/1) == expected["legal"]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    observation = Combat.observe(combat)
    assert observation.state.zones["player"].draw_count == length(expected["draw"])
    refute Map.has_key?(observation.state, :rng)
    refute Map.has_key?(observation.state.zones["player"], :draw)

    assert Map.keys(observation.cards) |> Enum.sort() ==
             Enum.sort(
               Enum.uniq(
                 zones.hand ++ zones.discard ++ zones.exhaust ++ zones.powers ++ zones.known_draw
               )
             )
  end

  test "fixed-intent multi-turn replays match Python choices, resources, piles and RNG" do
    for example <- @fixtures["cases"] do
      {combat, _} = Combat.start(build(example["seed"], example["hp"]))

      combat =
        if block = example["initial_block"],
          do: put_in(combat.state.actors["player"].block, block),
          else: combat

      assert_snapshot(combat, example["initial"])

      Enum.reduce(example["steps"], combat, fn step, combat ->
        action = action(step["action"])
        assert action == Codec.decode_combat_action(Codec.encode_combat_action(action))
        preview = Combat.preview(combat, action)
        {next, trace} = Combat.step(combat, action)
        worker = Codec.decode_combat(Codec.encode_combat(combat))
        assert Combat.step(worker, action) == {next, trace}

        if Map.get(preview, :status) != :requires_chance,
          do: assert(preview == %{observation: Combat.observe(next), trace: trace})

        next = finish_discards(next)
        assert_snapshot(next, Map.merge(step["after"], step["rule_after_overrides"] || %{}))
        next
      end)
    end
  end

  test "the starter prototype and optional Lucky Shield reproduce Python's opening decision sequence" do
    for example <- @fixtures["prototype"] do
      combat =
        Spire.Content.Prototype.combat(example["seed"], lucky_shield: example["lucky_shield"])

      {combat, _} = Combat.start(combat)

      combat =
        case Combat.legal_actions(combat) do
          [{:reaction, id}] ->
            {next, _} = Combat.step(combat, {:reaction, id})
            next

          _ ->
            combat
        end

      assert prototype_snapshot(combat) == example["initial"]

      Enum.reduce(example["steps"], combat, fn frame, combat ->
        action =
          Enum.find(Combat.legal_actions(combat), fn
            {:play, card} -> card_key(combat, card.copy) == frame["play"]
            _ -> false
          end)

        restored = Codec.decode_combat(Codec.encode_combat(combat))
        {next, _} = Combat.step(restored, action)
        assert prototype_snapshot(next) == frame["after"]
        next
      end)
    end
  end

  defp prototype_snapshot(combat) do
    seen = Combat.observe(combat)
    player = seen.state.actors["player"]

    %{
      "hp" => player.hp,
      "enemy_hp" => seen.state.actors["enemy"].hp,
      "energy" => player.energy,
      "block" => player.block,
      "hand" => Enum.map(seen.state.zones["player"].hand, &card_key(combat, &1)),
      "plays" => for({:play, card} <- seen.legal_actions, do: card_key(combat, card.copy))
    }
  end

  defp card_key(combat, copy), do: Catalog.card!(combat.catalog, combat.state, copy).key

  test "start abilities occur after draws and simultaneous combat/start abilities are choices" do
    combat = build()

    trigger =
      Trigger.new(
        :turn_start,
        Effect.gain_block("player", Quantity.as(:block, Quantity.resource("player", :hand_count)))
      )

    first = Trigger.new(:combat_start, Effect.gain_energy("player", Quantity.literal(:energy, 1)))

    state =
      combat.state |> Reactions.register("turn", trigger) |> Reactions.register("combat", first)

    {combat, _} = Combat.start(%{combat | state: state})
    assert length(Combat.legal_actions(combat)) == 2
    assert Enum.all?(Combat.legal_actions(combat), &match?({:reaction, _}, &1))
    assert length(State.zones!(combat.state, "player").hand) == 3

    {:reaction, id} =
      Enum.find(Combat.legal_actions(combat), fn {:reaction, id} ->
        Enum.find(combat.state.reactions.pending, &(&1.id == id)).trigger == "turn"
      end)

    {next, _} = Combat.step(combat, {:reaction, id})
    assert State.actor!(next.state, "player").block == 3
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "end-turn reactions precede chosen discard order, and card play is forbidden during discard" do
    combat = build()

    state =
      Reactions.register(
        combat.state,
        "end",
        Trigger.new(:turn_end, Effect.gain_block("player", Quantity.literal(:block, 2)))
      )

    {combat, _} = Combat.start(%{combat | state: state})
    hand = State.zones!(combat.state, "player").hand
    {ending, _} = Combat.step(combat, :end_turn)
    assert ending.phase == :discard
    [{:reaction, id}] = Combat.legal_actions(ending)
    {ending, _} = Combat.step(ending, {:reaction, id})
    assert Combat.legal_actions(ending) == Enum.map(hand, &{:discard, &1})
    chosen = List.last(hand)

    assert Codec.decode_combat_action(Codec.encode_combat_action({:discard, chosen})) ==
             {:discard, chosen}

    {next, _} = Combat.step(ending, {:discard, chosen})
    assert State.zones!(next.state, "player").discard == [chosen]
    assert_raise ArgumentError, fn -> Combat.step(next, {:play, Action.play_card(hd(hand))}) end
  end

  test "post-enemy next-turn draws remain unknown in previews and player/enemy Block reset separately" do
    {combat, _} = Combat.start(build())
    # A valid checkpoint at the end of Play with no hand avoids a discard decision.
    zones = State.zones!(combat.state, "player")
    state = State.put_zones(combat.state, "player", %{zones | hand: [], discard: zones.hand})
    state = State.put_actor(state, "player", %{State.actor!(state, "player") | block: 3})
    state = State.put_actor(state, "enemy", %{State.actor!(state, "enemy") | block: 5})
    combat = %{combat | state: state}
    preview = Combat.preview(combat, :end_turn)
    assert preview.status == :requires_chance
    assert preview.observation.state.actors["player"].hp == 10
    assert preview.observation.state.actors["player"].block == 0
    assert preview.observation.state.actors["enemy"].block == 0
    refute Enum.any?(preview.trace, &(&1.op == :draw))
    {next, _} = Combat.step(combat, :end_turn)
    assert next.turn == 2
    assert next.phase == :play
    assert State.actor!(next.state, "player").hp == 10
    assert State.actor!(next.state, "player").energy == 3
  end

  test "serialized combat checkpoints reproduce action results on independent workers" do
    {combat, _} = Combat.start(build(42))
    encoded = Codec.encode_combat(combat)
    action = hd(Combat.legal_actions(combat))
    encoded_action = Codec.encode_combat_action(action)
    expected = Combat.step(combat, action)

    tasks =
      for _ <- 1..4,
          do:
            Task.async(fn ->
              Combat.step(
                Codec.decode_combat(encoded),
                Codec.decode_combat_action(encoded_action)
              )
            end)

    assert Enum.all?(Task.await_many(tasks), &(&1 == expected))
  end

  test "enemy-start reactions pause the phase and can prevent a defeated enemy from acting" do
    {base, _} = Combat.start(build())
    zones = State.zones!(base.state, "player")
    state = State.put_zones(base.state, "player", %{zones | hand: [], discard: zones.hand})

    state = %{
      state
      | actors: Map.put(state.actors, "second", Actor.new(:enemy, 5, 5)),
        enemy_layout: %{state.enemy_layout | rows: Map.put(state.enemy_layout.rows, "second", 0)}
    }

    state =
      Reactions.register(
        state,
        "interrupt",
        Trigger.new(
          :enemy_turn_start,
          Effect.damage("enemy", Quantity.literal(:damage, 99)),
          actor: "enemy"
        )
      )

    combat =
      Combat.new(
        state,
        base.catalog,
        "player",
        ["enemy", "second"],
        Map.put(base.enemy_rules, "second", base.enemy_rules["enemy"]),
        phase: :play,
        turn: 1,
        hand_size: 3
      )

    {paused, _} = Combat.step(combat, :end_turn)
    assert paused.phase == :enemy_body
    assert paused.acting_enemy == "enemy"
    assert Codec.decode_combat(Codec.encode_combat(paused)) == paused
    [{:reaction, id}] = Combat.legal_actions(paused)
    {next, trace} = Combat.step(paused, {:reaction, id})
    assert next.phase == :play
    assert next.turn == 2
    assert State.actor!(next.state, "enemy").hp == 0
    assert State.actor!(next.state, "player").hp == 8
    assert Enum.count(trace, &(&1.op == :hit)) == 1
  end
end
