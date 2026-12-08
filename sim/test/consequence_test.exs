defmodule Spire.ConsequenceTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Combat,
    Consequence,
    Die,
    DieControl,
    Effect,
    ModelObservation,
    Power,
    PowerChange,
    Program,
    Quantity,
    RNG,
    Reactions,
    Relic,
    Run,
    RunItems,
    RunMap,
    Scry,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Relics
  alias Spire.RunMap.Room

  @self Target.relative(:self)
  @target Target.relative(:target)
  @play {:play, Action.play_card("test")}
  @attack {:play, Action.play_card("test", "e")}

  defp assert_preview(state, action) do
    preview = Consequence.preview(state, action)
    assert preview == Spire.ObservedConsequence.preview(state, action)
    preview
  end

  defp q(unit, value), do: Quantity.literal(unit, value)

  defp combat(body, options) do
    attack? = Keyword.get(options, :attack, false)
    actor = Actor.new(:player, 8, 10, energy: 3, block: 19, weak: 1)
    enemy = Actor.new(:enemy, Keyword.get(options, :enemy_hp, 7), 7, block: 2, vulnerable: 2)
    trigger = Trigger.new(:card_drawn, Effect.gain_energy(@self, q(:energy, 2)))

    cards = [
      Card.new("test", q(:energy, 1), if(attack?, do: :attack, else: :skill), body,
        target: if(attack?, do: :enemy, else: :none)
      ),
      Card.new("known", q(:energy, 0), :status, Program.sequence([]),
        on_draw: Effect.lose_hp(@self, q(:hp, 1))
      ),
      Card.new("a", q(:energy, 0), :skill, Program.sequence([]), intrinsic: [trigger]),
      Card.new("b", q(:energy, 0), :skill, Program.sequence([]))
    ]

    state =
      State.new(%{"p" => actor, "e" => enemy}, Keyword.get(options, :seed, 0))
      |> State.put_zones("p", Keyword.get(options, :zones, Zones.new(hand: ["test"])))

    catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))
    state = %{state | die: %Die{face: 2, initial: 2, locked: true}}

    Combat.new(
      state,
      catalog,
      "p",
      ["e"],
      %{"e" => Program.hits(@self, [@target], [q(:damage, 2)])},
      phase: :play,
      turn: 1
    )
  end

  test "uses the engine's per-hit arithmetic and keeps direct HP loss, healing and payment separate" do
    body =
      Program.sequence([
        Effect.gain_block(@self, q(:block, 4)),
        Effect.lose_hp(@self, q(:hp, 2)),
        Effect.heal(@self, q(:hp, 1)),
        Program.hits(@self, [@target], [q(:damage, 3)], q(:count, 2))
      ])

    combat = combat(body, attack: true)
    feature = assert_preview(combat, @attack)
    {next, _} = Combat.step(combat, @attack)

    assert feature.status == :resolved
    assert feature.targets["p"].block_gained == 1
    assert feature.targets["p"].block_discarded_from_grants == 3
    assert feature.targets["p"].direct_hp_lost == 2
    assert feature.targets["p"].hp_healed == 1
    assert feature.targets["p"].energy_spent == 1
    assert feature.targets["p"].weak_consumed == 1
    assert feature.targets["e"].vulnerable_consumed == 1
    assert feature.targets["e"].effective_damage == 6
    assert feature.targets["e"].block_consumed == 2
    assert feature.targets["e"].damage_hp_lost == 4
    assert feature.targets["e"].hit_count == 2
    assert feature.actors["p"].delta.hp == next.state.actors["p"].hp - combat.state.actors["p"].hp
    assert feature.actors["p"].delta.energy == -1
    assert feature.actors["e"].delta.hp == -4

    lethal = assert_preview(combat(body, attack: true, enemy_hp: 3), @attack)
    assert lethal.outcome == :won
    assert lethal.targets["e"].defeated
    assert lethal.targets["e"].tokens_cleared.vulnerable == 2
  end

  test "known draw including its callback is deterministic and the hidden suffix stays behind chance" do
    body =
      Program.sequence([
        Effect.gain_block(@self, q(:block, 4)),
        Effect.draw(@self, q(:count, 2)),
        Effect.gain_energy(@self, q(:energy, 5))
      ])

    left =
      combat(body,
        zones: Zones.new(hand: ["test"], draw: ["a", "b", "known"], known_top: ["known"])
      )

    right =
      combat(body,
        seed: 51,
        zones: Zones.new(hand: ["test"], draw: ["b", "a", "known"], known_top: ["known"])
      )

    assert ModelObservation.observe(left) == ModelObservation.observe(right)
    assert Combat.preview(left, @play) == Combat.preview(right, @play)
    assert feature = assert_preview(left, @play)
    assert feature == assert_preview(right, @play)
    assert feature.boundary == %{kind: :requires_chance, op: :draw, unknown_draws_remaining: 1}
    assert feature.known_cards_drawn_count == 1
    assert feature.targets["p"].direct_hp_lost == 1
    assert feature.actors["p"].delta.energy == -1

    {a, _} = Combat.step(left, @play)
    {b, _} = Combat.step(right, @play)
    refute State.zones!(a.state, "p").hand == State.zones!(b.state, "p").hand

    known =
      combat(body,
        zones: Zones.new(hand: ["test"], draw: ["a", "known"], known_top: ["known", "a"])
      )

    assert assert_preview(known, @play).known_cards_drawn_count == 2
    assert assert_preview(known, @play).status == :requires_reaction
  end

  test "unseen copies and their dormant intrinsic rules do not change the model input" do
    draw = Effect.draw(@self, q(:count, 1))
    left = combat(draw, zones: Zones.new(hand: ["test"], draw: ["a", "known"]))
    right = combat(draw, zones: Zones.new(hand: ["test"], draw: ["b", "known"]))

    assert Map.keys(ModelObservation.observe(left).cards) == ["test"]
    assert ModelObservation.observe(left) == ModelObservation.observe(right)
    assert assert_preview(left, @play) == assert_preview(right, @play)
    assert assert_preview(left, @play).known_cards_drawn_count == 0
  end

  test "scarce area Poison exposes the public allocation constraint before choosing a target" do
    poison = Effect.apply_poison(Spire.EnemySelection.all(), q(:poison, 1))
    combat = combat(poison, zones: Zones.new(hand: ["test"]))
    actors = Map.put(combat.state.actors, "other", Actor.new(:enemy, 8, 8))
    state = %{combat.state | actors: actors, enemy_layout: Spire.EnemyLayout.new(actors)}
    {state, _} = Spire.Resolver.resolve(state, Effect.apply_poison("e", q(:poison, 29)))
    idle = Program.sequence([])

    combat =
      Combat.new(state, combat.catalog, "p", ["e", "other"], %{"e" => idle, "other" => idle},
        phase: :play,
        turn: 1
      )

    feature = assert_preview(combat, @play)
    assert feature == assert_preview(put_in(combat.state.rng, RNG.new(89)), @play)
    assert feature.boundary.kind == :requires_chance
    assert feature.boundary.op == :apply_poison

    assert feature.boundary.allocation == %{
             pool_remaining: 1,
             amount_per_target: 1,
             targets: %{ordering: :unordered, items: MapSet.new(["e", "other"])}
           }

    assert feature.actors["e"].poison_delta == 0
    assert feature.actors["other"].poison_delta == 0
    {next, _} = Combat.step(combat, @play)
    assert Spire.Poison.remaining(next.state) == 0
  end

  test "area damage, discard steps, and a terminal loss match observed consequences" do
    area = Effect.damage(Spire.EnemySelection.all(), q(:damage, 2))
    initial = combat(area, zones: Zones.new(hand: ["test", "a", "b"]))
    actors = Map.put(initial.state.actors, "other", Actor.new(:enemy, 8, 8))
    state = %{initial.state | actors: actors, enemy_layout: Spire.EnemyLayout.new(actors)}
    idle = Program.sequence([])

    area_combat =
      Combat.new(state, initial.catalog, "p", ["e", "other"], %{"e" => idle, "other" => idle},
        phase: :play,
        turn: 1
      )

    assert Map.keys(assert_preview(area_combat, @play).targets) |> Enum.sort() ==
             ["e", "other", "p"]

    assert assert_preview(initial, :end_turn).boundary.op == :discard

    losing =
      initial
      |> put_in([Access.key!(:state), Access.key!(:actors), "p", Access.key!(:hp)], 1)
      |> put_in([Access.key!(:state), Access.key!(:actors), "p", Access.key!(:block)], 0)

    {waiting, _} = Combat.step(losing, :end_turn)
    assert assert_preview(waiting, {:discard, "test"}).boundary.op == :discard
    {waiting, _} = Combat.step(waiting, {:discard, "test"})
    {waiting, _} = Combat.step(waiting, {:discard, "a"})
    assert assert_preview(waiting, {:discard, "b"}).outcome == :lost
  end

  test "resolved preview states can be reused for subsequent actions" do
    combat =
      combat(Effect.draw(@self, q(:count, 1)),
        zones: Zones.new(hand: ["test", "b"], draw: ["known"], known_top: ["known"])
      )

    for action <- [@play, :end_turn] do
      {preview, %{combat: next}} = Consequence.preview_with_transition(combat, action)
      assert preview == assert_preview(combat, action)
      assert next == elem(Combat.step(combat, action), 0)

      for continuation <- Combat.legal_actions(next) do
        %{combat: following} = transition = Combat.preview_transition(next, continuation)
        observation = Combat.preview(next, continuation)
        assert Map.delete(transition, :combat) == Map.delete(observation, :observation)
        assert observation.observation == Combat.observe(following)
      end
    end

    assert Combat.preview_transition_if_legal(combat, :lock_die) == nil
    assert_raise ArgumentError, fn -> Combat.preview_transition(combat, :lock_die) end
  end

  test "a known on-draw card put back on top remains visible to the next draw" do
    zones = Zones.new(hand: ["test"], draw: ["a", "b", "known"], known_top: ["known"])
    combat = combat(Effect.draw(@self, q(:count, 2)), zones: zones)
    put_back = Spire.CardMove.new(@self, Spire.CardRef.relative(:source), :hand, :draw)
    catalog = put_in(combat.catalog.definitions["known"].on_draw, put_back)
    feature = assert_preview(catalog, @play)
    assert feature.status == :resolved
    assert feature.known_cards_drawn_count == 2
  end

  test "Scry uses only the visible prefix and can stop at a visible decision" do
    rule = Scry.new(@self, q(:count, 2))

    hidden =
      combat(rule,
        zones: Zones.new(hand: ["test"], draw: ["a", "b", "known"], known_top: ["known"])
      )

    other = put_in(hidden.state.zones["p"].draw, ["b", "a", "known"])
    assert assert_preview(hidden, @play) == assert_preview(other, @play)
    assert assert_preview(hidden, @play).boundary.op == :scry
    assert assert_preview(hidden, @play).status == :requires_chance

    visible = put_in(hidden.state.zones["p"].known_top, ["known", "b"])

    assert assert_preview(visible, @play).boundary ==
             %{kind: :requires_choice, op: :scry, minimum: 0, maximum: 2}
  end

  test "die rerolls stop before a future face and locked enemy damage stays observable" do
    initial = combat(Program.sequence([]), zones: Zones.new())

    reroll_state =
      DieControl.register(
        %{initial.state | die: %{initial.state.die | locked: false}},
        "reroll",
        DieControl.new(:reroll)
      )

    reroll = %{initial | state: reroll_state, phase: :die_modify}
    action = {:die_control, "reroll", nil}

    assert assert_preview(reroll, action) ==
             assert_preview(put_in(reroll.state.rng, RNG.new(20)), action)

    assert assert_preview(reroll, action).boundary.op == :roll_die
    feature = assert_preview(initial, :end_turn)
    assert feature.end_turn.reached_end_of_enemy_turn
    assert feature.end_turn.survives_enemy_turn
    assert feature.targets["p"].effective_damage == 2
    assert feature.targets["p"].block_consumed == 2
    assert feature.boundary.op == :roll_die
  end

  test "projection retains flags, caps, ordered batches and opaque per-frame reaction handles" do
    zones =
      Zones.new(
        hand: ["test", "a"],
        retained: ["test"],
        retain_grants: ["a"],
        free_grants: ["test"],
        cost_discounts: %{"a" => 2},
        discard: ["b", "known"]
      )

    combat = combat(Program.sequence([]), zones: zones)

    source =
      Power.new("rename-me", [
        Trigger.new(:card_played, Effect.gain_block(@self, q(:block, 1)), max_per_turn: 2)
      ])

    {state, _} =
      PowerChange.resolve(combat.state, PowerChange.new(:apply_power, "p", source, q(:count, 1)))

    {state, _id} =
      Reactions.schedule(state, Trigger.new(:card_played, Effect.heal("p", q(:hp, 1))))

    combat = %{combat | state: state, end_protected: ["a"]}

    public = ModelObservation.observe(combat)
    hand = public.state.zones["p"].hand
    assert hand.ordering == :unordered
    assert hand.items["test"].retained and hand.items["test"].free_cost
    assert hand.items["a"].retain_granted and hand.items["a"].end_protected
    assert hand.items["a"].cost_discount.value == 2
    assert public.state.zones["p"].discard_top == "known"
    assert public.state.resource_caps.actors["p"].block == 20
    assert public.state.resource_caps.actors["e"].block == nil
    assert public.state.resource_caps.shared_poison == 30
    assert public.enemy_order == %{ordering: :ordered, items: ["e"]}
    reordered = put_in(combat.state.zones["p"].hand, ["a", "test"])
    assert ModelObservation.observe(reordered) == public

    feature = assert_preview(combat, @play)
    assert feature.boundary.kind == :requires_reaction
    assert feature.queued_reaction_count == 2

    assert %{ordering: :ordered, items: [%{ordering: :unordered, multiplicities: mechanics}]} =
             feature.queued_reactions

    assert map_size(mechanics) == 2
    {next, _} = Combat.step(combat, @play)
    seen = ModelObservation.observe(next)
    assert %{triggers: _, pending: %{ordering: :ordered, items: [batch]}} = seen.state.reactions
    assert batch.ordering == :unordered
    assert MapSet.size(batch.items) == 2

    assert Enum.all?(seen.legal_actions.items, fn action ->
             ModelObservation.engine_action(next, action) in Combat.legal_actions(next)
           end)

    dump = inspect(seen, limit: :infinity)

    for internal <- [
          "@power/",
          "@intrinsic/",
          "@scheduled/",
          "rename-me",
          "next_id",
          "next_batch",
          "next_schedule"
        ],
        do: refute(dump =~ internal)

    different_counters = %{
      combat.state.reactions
      | next_id: 40,
        next_batch: 65,
        next_schedule: 90
    }

    shifted = put_in(combat.state.reactions, different_counters)
    {shifted_next, _} = Combat.step(shifted, @play)
    assert ModelObservation.observe(shifted_next) == seen
  end

  test "rule features preserve signed die shifts and quantities without Power identity" do
    power = Power.new("first", [])
    apply = fn definition -> PowerChange.new(:apply_power, @self, definition, q(:count, 1)) end
    renamed = apply.(%{power | key: "second"})
    assert Program.mechanics(apply.(power)) == Program.mechanics(renamed)

    card = fn body -> Card.new("card", q(:energy, 0), :power, body) end
    assert Card.mechanics(card.(apply.(power))) == Card.mechanics(card.(renamed))

    rule = DieControl.new(:adjust, delta: -1, max_uses: 2) |> DieControl.mechanics()

    assert %{delta: %{unit: :die_step, value: -1}, max_uses: %{unit: :count, value: 2}} =
             ModelObservation.mechanics(rule)

    rule = Quantity.scale(q(:damage, 3), 2) |> Quantity.mechanics()
    assert ModelObservation.mechanics(rule).factor == %{op: :literal, unit: :count, value: 2}
  end

  test "active Powers and Relics use opaque action handles based on their mechanics" do
    active_power = fn key, block ->
      body = Effect.gain_block(@self, q(:block, block))
      active = Trigger.new(:turn_end, body, actor: @self, max_per_turn: 1)
      Power.new(key, [], active: active)
    end

    active_relic = fn key, energy ->
      active = Relic.active(Effect.gain_energy(@self, q(:energy, energy)), max_per_combat: 1)
      Relic.new(key, Power.new(key, [], active: active))
    end

    build = fn powers, relics ->
      combat = combat(Program.sequence([]), [])

      state =
        Enum.reduce(powers, combat.state, fn power, state ->
          {state, _} =
            PowerChange.resolve(state, PowerChange.new(:apply_power, "p", power, q(:count, 1)))

          state
        end)

      %{combat | state: Enum.reduce(relics, state, &Relic.install(&2, "p", &1))}
    end

    powers = [active_power.("power-alpha", 1), active_power.("power-zulu", 2)]
    relics = [active_relic.("relic-alpha", 1), active_relic.("relic-zulu", 2)]
    combat = build.(powers, relics)
    seen = ModelObservation.observe(combat)

    assert seen == ModelObservation.observe(build.(rename_first(powers, "power-zz"), relics))
    assert seen == ModelObservation.observe(build.(powers, rename_first(relics, "relic-zz")))
    assert_no_source_keys(seen, Enum.map(powers ++ relics, & &1.key))
    assert map_size(seen.activation_sources) == 4

    engine_powers = State.observe(combat.state).powers["p"]

    activations =
      for {kind, key} = action <- Combat.legal_actions(combat),
          kind in [:activate_power, :use_relic],
          into: %{} do
        mechanics = ModelObservation.mechanics(Map.fetch!(engine_powers, key))

        {{^kind, slot} = model_action, ^mechanics} =
          Enum.find(seen.activation_sources, fn {{tag, _}, source} ->
            tag == kind and source == mechanics
          end)

        assert is_integer(slot)
        {model_action, action}
      end

    assert_round_trip(combat, seen, activations)
  end

  test "die-control relics hide source keys before and after a tentative change" do
    abacus = Relics.fetch!("BGTheAbacus")
    toolbox = Relics.fetch!("BGToolbox")
    loaded_die = Relics.fetch!("BoardGame:BGTheDieRelic")

    selector =
      Relic.new("selecting-relic", Power.new("selector-power", []),
        die_control: DieControl.new(:select, max_uses: 2)
      )

    build = fn relics ->
      combat = combat(Program.sequence([]), zones: Zones.new())
      state = Enum.reduce(relics, combat.state, &Relic.install(&2, "p", &1))
      %{combat | state: %{state | die: %{state.die | locked: false}}, phase: :die_modify}
    end

    relics = [abacus, toolbox, loaded_die, selector]
    combat = build.(relics)
    renamed = build.(rename_first(relics, "renamed-abacus"))
    seen = ModelObservation.observe(combat)
    keys = ["selector-power" | Enum.map(relics, & &1.key)]

    assert seen == ModelObservation.observe(renamed)
    assert_no_source_keys(seen, keys)
    assert %{ordering: :unordered, items: controls} = seen.state.die_controls
    assert map_size(controls) == 3

    sources =
      for {slot, rule} <- controls, into: %{} do
        assert is_integer(slot)

        relic =
          Enum.find([abacus, toolbox, selector], fn relic ->
            relic.die_control.mode == rule.mode and relic.die_control.delta == rule.delta.value
          end)

        assert rule.uses_remaining.value == relic.die_control.max_uses
        {slot, PowerChange.item_key(:relic, relic.key)}
      end

    expected_actions = fn observation ->
      for {:die_control, slot, value} = action <- observation.legal_actions.items,
          into: %{},
          do: {action, {:die_control, Map.fetch!(sources, slot), value}}
    end

    expected = expected_actions.(seen)

    assert_round_trip(combat, seen, expected)

    {model_action, engine_action} =
      Enum.find(expected, fn {_, action} ->
        action == {:die_control, PowerChange.item_key(:relic, abacus.key), nil}
      end)

    {tentative, _} = Combat.step(combat, engine_action)

    {renamed_tentative, _} =
      Combat.step(renamed, ModelObservation.engine_action(renamed, model_action))

    seen = ModelObservation.observe(tentative)
    assert seen == ModelObservation.observe(renamed_tentative)
    assert_no_source_keys(seen, keys)
    assert seen.state.die_controls.items[seen.state.die.pending].delta.value == 1
    assert_round_trip(tentative, seen, expected_actions.(seen))
  end

  defp rename_first([first | rest], key), do: [%{first | key: key} | rest]

  defp assert_no_source_keys(observation, keys) do
    dump = inspect(observation, limit: :infinity)
    for key <- ["@relic/", "@potion/", "@power/" | keys], do: refute(dump =~ key)
  end

  defp assert_round_trip(combat, observation, expected) do
    translated =
      Enum.map(observation.legal_actions.items, fn action ->
        engine_action = ModelObservation.engine_action(combat, action)
        expected_action = Map.get(expected, action, action)
        assert engine_action == expected_action
        assert Combat.step(combat, engine_action) == Combat.step(combat, expected_action)
        engine_action
      end)

    assert Enum.sort(translated) == Enum.sort(Combat.legal_actions(combat))

    assert ModelObservation.combat_action_pairs(combat) ==
             observation.legal_actions.items |> Enum.zip(translated) |> Enum.sort()
  end

  test "run previews describe deterministic rest and the resolution boundary of visible rooms" do
    card = Card.new("test", q(:energy, 0), :skill, Program.sequence([]))

    items =
      RunItems.new(
        State.new(%{"p" => Actor.new(:player, 5, 10)}),
        "p",
        Catalog.new([card], %{"test" => "test"}),
        ["test"]
      )

    make = fn kind ->
      map =
        RunMap.new(
          [
            %Room{key: "rest", kind: :campfire, row: 0},
            %Room{key: "future", kind: kind, row: 1, token: true}
          ],
          [{"rest", "future"}],
          "rest"
        )

      run = Run.new(items, %{exordium: map})
      run = put_in(run.items.state.actors["p"].hp, 5)
      Run.step(run, {:enter_room, "rest"})
    end

    for {kind, boundary} <- [event: :event_reveal, shop: :merchant_stock] do
      run = make.(kind)

      assert [%{key: "future", kind: ^kind}] =
               Enum.filter(ModelObservation.observe(run).map.rooms.items, &(&1.key == "future"))

      assert assert_preview(run, :rest).actors["p"].delta.hp == 3
      run = Run.step(run, :rest)

      assert assert_preview(run, {:enter_room, "future"}).boundary == %{
               kind: :requires_resolution,
               op: boundary
             }
    end
  end
end
