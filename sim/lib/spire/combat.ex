defmodule Spire.Combat do
  @moduledoc "Single-player fixed-intent combat phases with explicit reaction decisions."
  alias Spire.{
    Action,
    CardPlay,
    CardAbilities,
    CardMove,
    Choices,
    Catalog,
    Condition,
    Die,
    DieControl,
    Effect,
    EncounterReward,
    EnemyPattern,
    EnemyTrack,
    EnemyMove,
    EnemyIntent,
    EnemyLayout,
    Event,
    Orbs,
    PotionInventory,
    Program,
    Quantity,
    Reactions,
    Relic,
    Resolver,
    RNG,
    State,
    Summon,
    Trigger,
    Shivs,
    Zones
  }

  @enforce_keys [:state, :catalog, :player, :enemy_order, :enemy_rules]
  defstruct [
    :state,
    :catalog,
    :player,
    :enemy_order,
    :enemy_rules,
    :acting_enemy,
    :encounter_reward,
    :run_encounter,
    phase: :setup,
    turn: 0,
    hand_size: 5,
    energy_per_turn: 3,
    remaining_enemies: [],
    enemy_tracks: %{},
    pending_intents: [],
    end_protected: [],
    ethereal_reactions: [],
    wrath_end_pending: false
  ]

  @type t :: %__MODULE__{}
  @phases [
    :setup,
    :start_turn,
    :draw,
    :roll,
    :die_modify,
    :die_lock,
    :intent_effects,
    :start_window,
    :facing,
    :choose_facing,
    :play,
    :discard,
    :enemy_reset,
    :enemy_next,
    :enemy_body,
    :enemy_after,
    :enemy_expiry,
    :combat_end,
    :won,
    :lost
  ]
  def phases, do: @phases

  def new(%State{} = state, %Catalog{} = catalog, player, enemy_order, enemy_rules, options \\ []) do
    {relics, options} = Keyword.pop(options, :relics, [])
    {potion_deck, options} = Keyword.pop(options, :potion_deck)
    state = if potion_deck, do: PotionInventory.put_deck(state, potion_deck), else: state
    state = Enum.reduce(relics, state, &Relic.install(&2, player, &1))
    state = Spire.CombatStats.put_round(state, player, Keyword.get(options, :turn, 0))
    state = CardAbilities.sync(state, catalog, player)
    enemy_rules = Map.new(enemy_rules, fn {id, rule} -> {id, EnemyPattern.coerce(rule)} end)

    tracks =
      Map.new(enemy_rules, fn {id, pattern} ->
        track = %EnemyTrack{}

        track =
          if state.die.locked,
            do: EnemyPattern.select(pattern, track, state.die.face),
            else: track

        {id, track}
      end)

    options = Keyword.put_new(options, :enemy_tracks, tracks)

    combat =
      struct!(
        __MODULE__,
        Keyword.merge(options,
          state: state,
          catalog: catalog,
          player: player,
          enemy_order: enemy_order,
          enemy_rules: enemy_rules
        )
      )

    combat |> EnemyIntent.sync() |> validate!()
  end

  def validate!(%__MODULE__{} = combat) do
    _ = Catalog.validate_instances!(combat.state, combat.catalog)
    if combat.encounter_reward, do: EncounterReward.validate!(combat.encounter_reward)

    unless is_nil(combat.run_encounter) or
             (is_integer(combat.run_encounter) and combat.run_encounter > 0),
           do: raise(ArgumentError, "invalid run encounter sequence")

    _ = Spire.CardHistory.validate_state!(combat.state)
    _ = Spire.CardAttachment.validate_state!(combat.state)
    _ = Spire.HpLossGuard.validate_state!(combat.state)
    _ = Spire.CardCopy.validate_state!(combat.state)
    _ = EnemyIntent.validate_state!(combat.state)

    unless combat.state.enemy_intents == EnemyIntent.selected(combat),
      do: raise(ArgumentError, "selected enemy intents disagree with combat tracks")

    _ = Spire.EnemyLayout.validate!(combat.state.enemy_layout, combat.state.actors)
    _ = Summon.validate_state!(combat.state)
    _ = Spire.EnemyArrival.validate_state!(combat.state)
    _ = Spire.EnemyRecovery.validate_state!(combat.state)
    _ = Spire.EnemyRegrowth.validate_state!(combat.state)
    _ = Spire.EnemyEscape.validate_state!(combat.state)
    _ = Spire.Stance.validate_state!(combat.state)
    _ = Shivs.validate_state!(combat.state)
    _ = Orbs.validate_state!(combat.state)
    _ = Spire.Poison.validate_state!(combat.state)
    _ = Die.validate!(combat.state.die)
    _ = DieControl.validate_state!(combat.state)
    _ = PotionInventory.validate_state!(combat.state)
    _ = Spire.PowerChange.validate_state!(combat.state)
    _ = Choices.validate_state!(combat.state)
    players = for {id, actor} <- combat.state.actors, actor.role == :player, do: id
    enemies = for {id, actor} <- combat.state.actors, actor.role == :enemy, do: id

    unless players == [combat.player] and Enum.sort(enemies) == Enum.sort(combat.enemy_order) and
             length(Enum.uniq(combat.enemy_order)) == length(combat.enemy_order) and enemies != [] and
             Enum.sort(Map.keys(combat.enemy_rules)) == Enum.sort(enemies) and
             Enum.sort(Map.keys(combat.enemy_tracks)) == Enum.sort(enemies) and
             Enum.all?(combat.pending_intents, &(&1 in enemies)) and
             is_list(combat.end_protected) and
             length(Enum.uniq(combat.end_protected)) == length(combat.end_protected) and
             Enum.all?(
               combat.end_protected,
               &(&1 in State.zones!(combat.state, combat.player).hand)
             ) and
             is_list(combat.ethereal_reactions) and
             length(Enum.uniq(combat.ethereal_reactions)) == length(combat.ethereal_reactions) and
             Enum.all?(combat.ethereal_reactions, fn id ->
               Enum.any?(combat.state.reactions.pending, &(&1.id == id))
             end) and
             combat.phase in @phases and is_integer(combat.turn) and combat.turn >= 0 and
             Spire.CombatStats.get(combat.state, combat.player).rounds_started == combat.turn and
             is_integer(combat.hand_size) and combat.hand_size > 0 and
             is_integer(combat.energy_per_turn) and combat.energy_per_turn in 1..6 and
             Enum.all?(combat.remaining_enemies, &(&1 in enemies)) and
             length(Enum.uniq(combat.remaining_enemies)) == length(combat.remaining_enemies) and
             (is_nil(combat.acting_enemy) or combat.acting_enemy in enemies) do
      raise ArgumentError, "invalid single-player combat configuration"
    end

    unless is_boolean(combat.wrath_end_pending) and
             (not combat.wrath_end_pending or combat.phase in [:discard, :won, :lost]) and
             (not combat.wrath_end_pending or combat.phase in [:won, :lost] or
                combat.state.reactions.pending != [] or not is_nil(combat.state.pending_choice)) and
             (combat.phase != :setup or
                (combat.turn == 0 and combat.state.reactions.pending == [])) and
             (combat.phase in [:setup, :start_turn, :combat_end, :won, :lost] or combat.turn > 0) and
             (combat.phase not in [:enemy_body, :enemy_after, :enemy_expiry] or
                not is_nil(combat.acting_enemy)) and
             (combat.phase != :combat_end or State.outcome(combat.state) == :won) and
             (combat.phase not in [:won, :lost] or
                (State.outcome(combat.state) == combat.phase and
                   Enum.all?(combat.state.shivs, fn {_, n} -> n == 0 end))) do
      raise ArgumentError, "inconsistent combat phase checkpoint"
    end

    Enum.each(combat.state.zones, fn {_id, zones} ->
      Zones.validate!(zones)

      Enum.each(
        zones.draw ++
          zones.hand ++
          zones.discard ++ zones.exhaust ++ zones.playing ++ zones.powers ++ zones.supply,
        &Catalog.card!(combat.catalog, combat.state, &1)
      )
    end)

    _ = State.zones!(combat.state, combat.player)

    Enum.each(combat.enemy_rules, fn {id, pattern} ->
      _ = EnemyPattern.validate_track!(pattern, Map.fetch!(combat.enemy_tracks, id))

      Enum.each(pattern.script ++ pattern.die_moves, fn move ->
        _ = Program.bind_targets(move.body, EnemyIntent.bindings(id, combat.player))
        _ = Program.bind_targets(move.intent, EnemyIntent.bindings(id, combat.player))

        if move.facing,
          do: Program.bind_targets(move.facing, EnemyIntent.bindings(id, combat.player))

        if move.sleep_until,
          do: Condition.bind_targets(move.sleep_until, EnemyIntent.bindings(id, combat.player))

        Enum.each(move.branches, fn {condition, _index} ->
          _ = Condition.bind_targets(condition, EnemyIntent.bindings(id, combat.player))
        end)
      end)
    end)

    selected_phase =
      combat.phase in [
        :intent_effects,
        :start_window,
        :facing,
        :choose_facing,
        :play,
        :discard,
        :enemy_reset,
        :enemy_next,
        :enemy_body,
        :enemy_after,
        :enemy_expiry
      ]

    unless not selected_phase or
             (combat.state.die.locked and
                Enum.all?(combat.enemy_tracks, fn {_id, track} -> not is_nil(track.selection) end)),
           do: raise(ArgumentError, "combat phase requires selected, locked enemy intents")

    unless combat.phase != :die_modify or
             (not combat.state.die.locked and combat.state.die.face in 1..6 and
                Enum.all?(combat.enemy_tracks, fn {_id, track} -> not is_nil(track.selection) end)),
           do: raise(ArgumentError, "die window requires a tentative observed face")

    combat
  end

  def start(%__MODULE__{phase: :setup} = combat), do: settle(combat, [], :execute)

  def legal_actions(%__MODULE__{} = combat) do
    case decision_window(combat) do
      :choice ->
        Enum.map(Choices.available(combat.state), &{Choices.action_tag(combat.state), &1})

      :die_modify ->
        DieControl.choices(combat.state) ++ [:lock_die]

      :reaction ->
        Enum.map(Reactions.available(combat.state), &{:reaction, &1})

      :won ->
        actions = PotionInventory.available(combat.state, combat.player, :outside_combat)

        if PotionInventory.offers(combat.state, combat.player) == [],
          do: actions,
          else: PotionInventory.reward_actions(combat.state, combat.player) ++ actions

      :choose_facing ->
        Enum.map(facing_rows(combat), &{:face_row, &1})

      :potion_reward ->
        PotionInventory.reward_actions(combat.state, combat.player) ++
          PotionInventory.available(combat.state, combat.player)

      :play ->
        PotionInventory.available(combat.state, combat.player) ++
          Enum.map(
            Spire.ActivePower.available(combat.state, combat.player, :activate_item),
            &{:use_relic, &1}
          ) ++
          Enum.map(
            Spire.ActivePower.available(combat.state, combat.player),
            &{:activate_power, &1}
          ) ++
          Enum.map(
            CardPlay.legal_actions(combat.state, combat.catalog, combat.player),
            &{:play, &1}
          ) ++
          Enum.map(
            if(Shivs.count(combat.state, combat.player) > 0,
              do: Shivs.targets(combat.state, combat.player),
              else: []
            ),
            &{:use_shiv, &1}
          ) ++
          if(State.actor!(combat.state, combat.player).miracles > 0,
            do: [:use_miracle, :end_turn],
            else: [:end_turn]
          )

      :discard ->
        Enum.map(discardable(combat), &{:discard, &1})

      :closed ->
        []
    end
  end

  defp decision_window(combat) do
    state = combat.state

    cond do
      state.run_item_request ->
        :closed

      combat.phase in [:lost, :setup] or
          (combat.phase not in [:combat_end, :won] and State.outcome(state) != :ongoing) ->
        :closed

      state.pending_choice ->
        :choice

      combat.phase == :die_modify ->
        :die_modify

      combat.phase == :die_lock ->
        :closed

      state.reactions.pending != [] ->
        :reaction

      state.reaction_continuations != [] ->
        :closed

      combat.phase == :play and PotionInventory.offers(state, combat.player) != [] ->
        :potion_reward

      combat.phase in [:won, :choose_facing, :play, :discard] ->
        combat.phase

      true ->
        :closed
    end
  end

  defp legal_action?(combat, :end_turn), do: decision_window(combat) == :play

  defp legal_action?(combat, {:play, %Action{} = action}) do
    decision_window(combat) == :play and
      CardPlay.legal_action?(combat.state, combat.catalog, combat.player, action)
  end

  defp legal_action?(combat, action), do: action in legal_actions(combat)

  def step(%__MODULE__{} = combat, action) do
    unless legal_action?(combat, action), do: raise(ArgumentError, "illegal combat action")
    {combat, trace} = act(combat, action, :execute)
    settle(combat, trace, :execute)
  end

  def preview(%__MODULE__{} = combat, action) do
    {%{combat: next}, result} = Map.split(preview_transition(combat, action), [:combat])
    Map.put(result, :observation, observe(next))
  end

  @doc """
  Previews a legal action up to the next boundary and returns private engine state.
  Use preview/2 for a public observation.
  """
  def preview_transition(%__MODULE__{} = combat, action) do
    preview_transition_if_legal(combat, action) || raise ArgumentError, "illegal combat action"
  end

  @doc "Like preview_transition/2, with nil for an unavailable action."
  def preview_transition_if_legal(%__MODULE__{} = combat, action) do
    if legal_action?(combat, action), do: do_preview_transition(combat, action)
  end

  defp do_preview_transition(combat, action) do
    result =
      case act(combat, action, :preview) do
        {next, trace} -> settle(next, trace, :preview)
        boundary -> boundary
      end

    case result do
      {next, trace} ->
        result = %{combat: next, trace: trace}

        cond do
          next.state.pending_choice || next.phase == :choose_facing ->
            Map.put(result, :status, :requires_choice)

          next.state.run_item_request ->
            Map.put(result, :status, :requires_run_choice)

          true ->
            result
        end

      {:chance, next, trace, effect} ->
        %{
          status: :requires_chance,
          combat: next,
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  def observe(%__MODULE__{} = combat) do
    zones = State.zones!(combat.state, combat.player)

    visible =
      zones.hand ++
        zones.discard ++
        zones.exhaust ++
        zones.playing ++
        zones.powers ++
        zones.scry ++ zones.attached ++ zones.known_top ++ zones.known_draw ++ zones.supply

    %{
      state: State.observe(combat.state),
      phase: combat.phase,
      turn: combat.turn,
      player: combat.player,
      encounter_reward:
        if(combat.encounter_reward, do: EncounterReward.mechanics(combat.encounter_reward)),
      enemy_order: combat.enemy_order,
      cards:
        Map.new(visible, fn copy ->
          {copy, Spire.Card.mechanics(Catalog.card!(combat.catalog, combat.state, copy))}
        end),
      enemy_rules:
        Map.new(combat.enemy_rules, fn {id, pattern} -> {id, EnemyPattern.mechanics(pattern)} end),
      enemy_tracks:
        Map.new(combat.enemy_tracks, fn {id, track} -> {id, Map.from_struct(track)} end),
      pending_intents: combat.pending_intents,
      end_protected: combat.end_protected,
      ethereal_reactions: combat.ethereal_reactions,
      wrath_end_pending: combat.wrath_end_pending,
      enemy_intents:
        Map.new(combat.enemy_tracks, fn {id, track} -> {id, observed_move(combat, id, track)} end),
      remaining_enemies: combat.remaining_enemies,
      acting_enemy: combat.acting_enemy,
      legal_actions: legal_actions(combat)
    }
  end

  defp observed_move(_combat, _id, %{selection: nil}), do: nil

  defp observed_move(combat, id, track) do
    move = EnemyPattern.move(combat.enemy_rules[id], track)
    status = EnemyMove.idle_status(move, combat.state, EnemyIntent.bindings(id, combat.player))
    Map.put(EnemyMove.mechanics(move), :idle_status, status)
  end

  defp act(combat, {:play, %Action{} = action}, mode) do
    result =
      if mode == :execute,
        do: CardPlay.play(combat.state, combat.catalog, combat.player, action),
        else: CardPlay.preview_transition(combat.state, combat.catalog, combat.player, action)

    wrap(combat, result)
  end

  defp act(combat, {tag, _index} = action, _mode)
       when tag in [:discard_potion, :skip_potion_offer, :claim_potion_offer] do
    {state, trace} = PotionInventory.resolve_reward(combat.state, combat.player, action)
    {%{combat | state: state}, [trace]}
  end

  defp act(combat, {:use_potion, index}, mode) do
    result =
      PotionInventory.use(combat.state, combat.player, index, mode,
        combat: combat.phase != :won,
        catalog: combat.catalog
      )

    wrap(combat, result)
  end

  defp act(combat, {tag, key}, mode) when tag in [:activate_power, :use_relic] do
    timing = if tag == :use_relic, do: :activate_item, else: :turn_end

    result =
      if mode == :execute,
        do:
          Spire.ActivePower.activate(combat.state, combat.player, key,
            timing: timing,
            combat: true,
            catalog: combat.catalog
          ),
        else:
          Spire.ActivePower.preview_transition(combat.state, combat.player, key,
            timing: timing,
            combat: true,
            catalog: combat.catalog
          )

    wrap(combat, result)
  end

  defp act(combat, {:reaction, id}, mode) do
    options = [combat: combat.phase not in [:combat_end, :won], catalog: combat.catalog]

    result =
      if mode == :execute,
        do: Reactions.resolve(combat.state, id, options),
        else: Reactions.preview_transition(combat.state, id, options)

    track_end_turn(combat, id, result)
  end

  defp act(combat, {:face_row, row}, mode) do
    state = EnemyLayout.put_player_row(combat.state, combat.player, row)

    rules =
      for {id, move} <- facing_moves(combat),
          state.enemy_layout.rows[id] == row,
          do: Program.bind_targets(move.facing, EnemyIntent.bindings(id, combat.player))

    rule = Program.sequence(rules)

    result =
      if mode == :execute,
        do: Program.run(state, rule, combat: true, catalog: combat.catalog),
        else: Program.preview_transition(state, rule, combat: true, catalog: combat.catalog)

    wrap(%{combat | phase: :play}, result)
  end

  defp act(combat, :use_miracle, mode) do
    rule =
      Program.sequence([
        Effect.spend_miracles(combat.player, Quantity.literal(:count, 1)),
        Effect.gain_energy(combat.player, Quantity.literal(:energy, 1))
      ])

    result =
      if mode == :execute,
        do: Program.run(combat.state, rule, combat: true, catalog: combat.catalog),
        else:
          Program.preview_transition(combat.state, rule, combat: true, catalog: combat.catalog)

    wrap(combat, result)
  end

  defp act(combat, {:use_shiv, target}, mode) do
    rule = Shivs.use(combat.player, target)

    result =
      if mode == :execute,
        do: Program.run(combat.state, rule, combat: true, catalog: combat.catalog),
        else:
          Program.preview_transition(combat.state, rule, combat: true, catalog: combat.catalog)

    wrap(combat, result)
  end

  defp act(combat, {tag, selected}, mode)
       when tag in [
              :choose_cards,
              :choose_enemy,
              :choose_player,
              :choose_option,
              :choose_scry_discards,
              :choose_shiv_overflow
            ] do
    options = [combat: combat.phase not in [:combat_end, :won], catalog: combat.catalog]

    result =
      if mode == :execute,
        do: Choices.resolve(combat.state, selected, options),
        else: Choices.preview_transition(combat.state, selected, options)

    track_end_turn(combat, :choice, result)
  end

  defp act(combat, :end_turn, _mode) do
    cards = State.zones!(combat.state, combat.player).hand

    events = [
      Event.new(:turn_end, combat.player, Quantity.literal(:count, 1))
      | Enum.map(
          cards,
          &Event.new(:card_turn_end, combat.player, Quantity.literal(:count, 1), &1)
        )
    ]

    state =
      combat.state
      |> Orbs.queue_passives(combat.player)
      |> queue_stance_damage(combat.player)
      |> Reactions.record_window(events)

    {%{
       combat
       | state: state,
         phase: :discard,
         end_protected: [],
         ethereal_reactions: []
     }, [%{op: :end_turn, turn: combat.turn}]}
  end

  defp act(combat, {:discard, copy}, _mode) do
    {state, movement} =
      CardMove.resolve(
        combat.state,
        CardMove.new(combat.player, copy, :hand, :discard, :end_turn)
      )

    {%{combat | state: state}, [%{op: :discard, card: copy, movement: movement}]}
  end

  defp act(combat, {:die_control, id, choice}, mode) do
    case DieControl.use(combat.state, combat.player, id, choice, mode) do
      {state, trace} ->
        {%{combat | state: state, enemy_tracks: select_tracks(combat, state)}, trace}

      {:chance, state, _, _} = boundary ->
        wrap(%{combat | enemy_tracks: select_tracks(combat, state)}, boundary)
    end
  end

  defp act(combat, :lock_die, _mode), do: {%{combat | phase: :die_lock}, []}

  defp settle(combat, trace, mode) do
    combat = sync_summons(combat)

    outcome = State.outcome(combat.state)

    cond do
      combat.state.run_item_request ->
        {combat, trace}

      outcome == :lost ->
        finish_terminal(combat, :lost, trace)

      outcome == :won and combat.phase not in [:combat_end, :won] ->
        begin_combat_end(combat, trace, mode)

      combat.phase == :combat_end and is_nil(combat.state.pending_choice) and
        combat.state.reactions.pending == [] and combat.state.reaction_continuations == [] ->
        finish_terminal(combat, :won, trace)

      not is_nil(combat.state.pending_choice) ->
        {combat, trace}

      combat.state.reactions.pending != [] and combat.phase not in [:die_modify, :die_lock] ->
        {combat, trace}

      combat.phase == :won and combat.state.reaction_continuations != [] ->
        advance(%{combat | phase: :combat_end}, trace, mode)

      combat.phase in [:play, :won] ->
        {combat, trace}

      combat.phase == :choose_facing ->
        {combat, trace}

      combat.phase == :die_modify ->
        {combat, trace}

      combat.phase == :discard and combat.wrath_end_pending ->
        finish_end_damage(combat, trace, mode)

      combat.phase == :discard and
          Spire.PowerChange.expiring_after_end_turn?(combat.state, combat.player) ->
        {state, expiry} = Spire.PowerChange.expire_after_end_turn(combat.state, combat.player)
        settle(%{combat | state: state}, trace ++ expiry, mode)

      combat.phase == :discard and discardable(combat) != [] ->
        {combat, trace}

      true ->
        advance(combat, trace, mode)
    end
  end

  defp finish_terminal(combat, outcome, trace) do
    state = combat.state |> Shivs.clear() |> Orbs.finish(combat.player)

    state = %{
      state
      | reactions: %{state.reactions | pending: []},
        pending_choice: nil,
        reaction_continuations: []
    }

    {%{
       combat
       | phase: outcome,
         state: state,
         end_protected: [],
         ethereal_reactions: [],
         wrath_end_pending: false
     }, trace}
  end

  @doc false
  def resume_run_item(%__MODULE__{state: %{run_item_request: nil}} = combat) do
    result = Program.resume_after_reactions(combat.state, catalog: combat.catalog)
    continue(combat, result, [], :execute)
  end

  defp begin_combat_end(combat, trace, mode) do
    # Victory closes the previous window before combat-end abilities are queued.
    state = %{
      combat.state
      | reactions: %{combat.state.reactions | pending: []},
        pending_choice: nil,
        reaction_continuations: []
    }

    event = Event.new(:combat_end, combat.player, Quantity.literal(:count, 1))
    state = Reactions.record(state, event)

    settle(
      %{
        combat
        | state: state,
          phase: :combat_end,
          end_protected: [],
          ethereal_reactions: [],
          wrath_end_pending: false
      },
      trace ++ [%{op: :combat_end}],
      mode
    )
  end

  defp queue_stance_damage(state, player) do
    amount = Spire.Stance.rules(State.stance!(state, player)).end_turn_damage

    if amount > 0 do
      body = Effect.damage(player, Quantity.literal(:damage, amount))
      {state, _id} = Reactions.schedule(state, Trigger.new(:turn_end, body, actor: player))
      state
    else
      state
    end
  end

  # Resume an end-turn window serialized before stance damage became a reaction.
  defp finish_end_damage(combat, trace, mode) do
    amount = Spire.Stance.rules(State.stance!(combat.state, combat.player)).end_turn_damage
    combat = %{combat | wrath_end_pending: false}

    if amount == 0 do
      settle(combat, trace, mode)
    else
      rule = Effect.damage(combat.player, Quantity.literal(:damage, amount))

      result =
        if mode == :execute,
          do: Program.run(combat.state, rule, combat: true, catalog: combat.catalog),
          else:
            Program.preview_transition(combat.state, rule, combat: true, catalog: combat.catalog)

      continue(combat, result, trace, mode)
    end
  end

  defp advance(%{phase: :combat_end} = combat, trace, mode) do
    result =
      Program.resume_after_reactions(combat.state,
        catalog: combat.catalog,
        preview: mode != :execute
      )

    continue(combat, result, trace, mode)
  end

  defp advance(%{phase: :setup} = combat, trace, mode) do
    state = combat.state |> State.put_stance(combat.player, :neutral) |> Orbs.setup(combat.player)
    combat = %{combat | state: %{state | combat_stats: %{}}}
    zones = State.zones!(combat.state, combat.player)
    # Initial setup shuffles the supplied deck once; no draw-order preview is exposed.
    if mode == :preview and length(zones.draw) > 1 do
      {:chance, combat, trace, %{op: :shuffle, target: combat.player}}
    else
      {draw, rng} = RNG.shuffle(combat.state.rng, zones.draw)

      state =
        State.put_zones(%{combat.state | rng: rng}, combat.player, %{
          zones
          | draw: draw,
            known_top: []
        })

      setup =
        Enum.map(combat.enemy_order, fn id ->
          Program.bind_targets(
            combat.enemy_rules[id].setup,
            EnemyIntent.bindings(id, combat.player)
          )
        end)
        |> Program.sequence()

      result =
        if mode == :execute,
          do: Program.run(state, setup, combat: true, catalog: combat.catalog),
          else: Program.preview_transition(state, setup, combat: true, catalog: combat.catalog)

      continue(%{combat | phase: :start_turn}, result, trace ++ [%{op: :combat_setup}], mode)
    end
  end

  defp advance(%{phase: :start_turn, state: %{death_arrivals: arrivals}} = combat, trace, mode)
       when map_size(arrivals) > 0 do
    owner = Enum.find(combat.enemy_order, &Map.has_key?(arrivals, &1))
    rule = Program.sequence(Map.fetch!(arrivals, owner))

    result =
      if mode == :execute,
        do: Program.run(combat.state, rule, combat: true, catalog: combat.catalog),
        else:
          Program.preview_transition(combat.state, rule, combat: true, catalog: combat.catalog)

    case result do
      {state, effects} ->
        state = %{state | death_arrivals: Map.delete(state.death_arrivals, owner)}
        continue(combat, {state, effects}, trace, mode)

      chance ->
        continue(combat, chance, trace, mode)
    end
  end

  defp advance(%{phase: :start_turn, state: %{regrowing: regrowing}} = combat, trace, mode)
       when map_size(regrowing) > 0 do
    {effects, state} = Spire.EnemyRegrowth.restore(combat.state)
    tracks = Enum.reduce(effects, combat.enemy_tracks, &Map.put(&2, &1.owner, %EnemyTrack{}))
    settle(%{combat | state: state, enemy_tracks: tracks}, trace ++ effects, mode)
  end

  defp advance(%{phase: :start_turn} = combat, trace, mode) do
    state = combat.state |> EnemyLayout.validate_distinct_rows!() |> Reactions.reset_turn()
    {state, expiry} = Spire.PowerChange.expire_before_turn_start(state, combat.player)
    actor = State.actor!(state, combat.player)

    block = Spire.Power.retained_on_reset(state, combat.player, :block)
    carryover = Spire.Power.retained_on_reset(state, combat.player, :energy)
    bonus = Spire.Power.turn_bonus(state, combat.player, :energy)
    energy = min(6, carryover + combat.energy_per_turn + bonus)
    next_actor = %{actor | energy: energy, block: block, hp_lost_this_turn: 0}
    state = State.put_actor(%{state | die: %Die{}}, combat.player, next_actor)
    leftover_block = max(0, actor.block - block)

    state =
      if leftover_block > 0,
        do: Spire.TurnStats.put_leftover_block(state, combat.player, leftover_block),
        else: state

    {state, after_reset} = Spire.PowerChange.expire_after_turn_reset(state, combat.player)
    zones = State.zones!(state, combat.player)
    state = State.put_zones(state, combat.player, %{zones | draw_blocked: false})

    reset = %{
      op: :turn_reset,
      player: combat.player,
      before: Map.from_struct(actor),
      after: Map.from_struct(next_actor)
    }

    tracks = Map.new(combat.enemy_tracks, fn {id, track} -> {id, %{track | selection: nil}} end)

    state =
      Reactions.record(
        state,
        Event.new(:turn_start_before_draw, combat.player, Quantity.literal(:count, 1))
      )

    combat = %{combat | state: state, enemy_tracks: tracks, turn: combat.turn + 1, phase: :draw}
    settle(combat, trace ++ expiry ++ [reset] ++ after_reset, mode)
  end

  defp advance(%{phase: :draw} = combat, trace, mode) do
    state = combat.state
    combat = %{combat | phase: :roll}
    draw_count = combat.hand_size + Spire.Power.turn_bonus(state, combat.player, :count)
    draw = Effect.draw(combat.player, Quantity.literal(:count, draw_count))

    result =
      if mode == :preview,
        do: Program.preview_transition(state, draw, catalog: combat.catalog, combat: true),
        else: Program.run(state, draw, catalog: combat.catalog, combat: true)

    continue(combat, result, trace, mode)
  end

  defp advance(%{phase: :start_window} = combat, trace, mode) do
    events =
      [
        Event.new(:turn_start, combat.player, Quantity.literal(:count, 1)),
        Event.new(:die_locked, combat.player, Quantity.literal(:die_face, combat.state.die.face))
      ] ++
        if combat.turn == 1,
          do: [Event.new(:combat_start, combat.player, Quantity.literal(:count, 1))],
          else: []

    state = Reactions.record_window(combat.state, events)

    phase =
      if Spire.Power.facing_role?(state, combat.player, :choose_player_row),
        do: :facing,
        else: :play

    settle(%{combat | state: state, phase: phase}, trace, mode)
  end

  defp advance(%{phase: :facing} = combat, trace, mode) do
    phase =
      if Spire.Power.facing_role?(combat.state, combat.player, :choose_player_row) and
           facing_rows(combat) != [],
         do: :choose_facing,
         else: :play

    settle(%{combat | phase: phase}, trace, mode)
  end

  defp advance(%{phase: :roll} = combat, trace, mode) do
    effect = Effect.roll_die(combat.player)

    if mode == :preview do
      {:chance, combat, trace, Resolver.chance(effect)}
    else
      {state, result} = Resolver.resolve(combat.state, effect)
      state = PotionInventory.register_die_controls(state, combat.player)
      phase = if DieControl.available(state) == [], do: :die_lock, else: :die_modify

      settle(
        %{combat | state: state, enemy_tracks: select_tracks(combat, state), phase: phase},
        trace ++ [result],
        mode
      )
    end
  end

  defp advance(%{phase: :die_lock} = combat, trace, mode) do
    {state, control_trace} = DieControl.commit(combat.state)
    {state, potion_trace} = PotionInventory.commit_die_control(state, combat.player)
    state = %{state | die: Die.lock(state.die)}

    tracks = select_tracks(combat, state)

    settle(
      %{
        combat
        | state: state,
          enemy_tracks: tracks,
          pending_intents: combat.enemy_order,
          phase: :intent_effects
      },
      trace ++ control_trace ++ potion_trace ++ [%{op: :die_locked, face: state.die.face}],
      mode
    )
  end

  defp advance(%{phase: :intent_effects, pending_intents: []} = combat, trace, mode),
    do: settle(%{combat | phase: :start_window}, trace, mode)

  defp advance(%{phase: :intent_effects, pending_intents: [id | rest]} = combat, trace, mode) do
    combat = %{combat | pending_intents: rest}

    if State.actor!(combat.state, id).hp == 0 do
      settle(combat, trace, mode)
    else
      rule =
        EnemyPattern.move(combat.enemy_rules[id], combat.enemy_tracks[id]).intent
        |> Program.bind_targets(EnemyIntent.bindings(id, combat.player))

      result =
        if mode == :execute,
          do: Program.run(combat.state, rule, combat: true, catalog: combat.catalog),
          else:
            Program.preview_transition(combat.state, rule, combat: true, catalog: combat.catalog)

      continue(combat, result, trace, mode)
    end
  end

  defp advance(%{phase: :discard} = combat, trace, mode) do
    zones = State.zones!(combat.state, combat.player)

    protected_only =
      Enum.reject(combat.end_protected, fn copy ->
        Catalog.card!(combat.catalog, combat.state, copy).retain or copy in zones.retain_grants
      end)

    retained = Enum.sort(zones.hand -- (protected_only ++ ordinary_discards(combat)))

    state =
      State.put_zones(combat.state, combat.player, %{
        zones
        | retained: retained,
          retain_grants: [],
          free_grants: [],
          cost_discounts: %{}
      })

    retained_trace =
      if retained == [], do: [], else: [%{op: :retain, cards: retained}]

    settle(
      %{combat | state: state, phase: :enemy_reset, end_protected: [], ethereal_reactions: []},
      trace ++ retained_trace,
      mode
    )
  end

  defp advance(%{phase: :enemy_reset} = combat, trace, mode) do
    {state, reset_trace} =
      Enum.reduce(combat.enemy_order, {combat.state, []}, fn id, {state, results} ->
        {state, before_reset} = Spire.PowerChange.expire_before_turn_start(state, id)
        remaining = Spire.Power.retained_on_reset(state, id, :block)
        amount = State.actor!(state, id).block - remaining

        {state, result} =
          Resolver.resolve(state, Effect.lose_block(id, Quantity.literal(:block, amount)))

        {state, after_reset} = Spire.PowerChange.expire_after_turn_reset(state, id)
        {state, results ++ before_reset ++ [result] ++ after_reset}
      end)

    settle(
      %{
        combat
        | state: state,
          phase: :enemy_next,
          remaining_enemies:
            Spire.EnemyLayout.action_order(combat.state.enemy_layout, combat.enemy_order, fn id ->
              EnemyPattern.move(combat.enemy_rules[id], combat.enemy_tracks[id]).acts_last
            end)
      },
      trace ++ reset_trace,
      mode
    )
  end

  defp advance(%{phase: :enemy_next, remaining_enemies: []} = combat, trace, mode),
    do: settle(%{combat | phase: :start_turn, acting_enemy: nil}, trace, mode)

  defp advance(%{phase: :enemy_next, remaining_enemies: [id | rest]} = combat, trace, mode) do
    combat = %{combat | remaining_enemies: rest, acting_enemy: id, phase: :enemy_body}

    combat =
      if State.actor!(combat.state, id).hp > 0,
        do: %{
          combat
          | state:
              Reactions.record(
                combat.state,
                Event.new(:enemy_turn_start, id, Quantity.literal(:count, 1))
              )
        },
        else: combat

    settle(combat, trace, mode)
  end

  defp advance(%{phase: :enemy_body} = combat, trace, mode) do
    if State.actor!(combat.state, combat.acting_enemy).hp == 0 do
      settle(%{combat | phase: :enemy_next}, trace, mode)
    else
      id = combat.acting_enemy
      move = EnemyPattern.move(combat.enemy_rules[id], combat.enemy_tracks[id])
      bindings = EnemyIntent.bindings(id, combat.player)
      rule = Program.bind_targets(move.body, bindings)

      trace =
        case EnemyMove.idle_status(move, combat.state, bindings) do
          nil -> trace
          status -> trace ++ [%{op: :enemy_idle, owner: id, status: status}]
        end

      result =
        if mode == :execute,
          do: Program.run(combat.state, rule, combat: true, catalog: combat.catalog),
          else:
            Program.preview_transition(combat.state, rule, combat: true, catalog: combat.catalog)

      continue(%{combat | phase: :enemy_after}, result, trace, mode)
    end
  end

  defp advance(%{phase: :enemy_after} = combat, trace, mode) do
    id = combat.acting_enemy

    track =
      EnemyPattern.advance(
        combat.enemy_rules[id],
        combat.enemy_tracks[id],
        combat.state,
        EnemyIntent.bindings(id, combat.player)
      )

    combat = %{combat | enemy_tracks: Map.put(combat.enemy_tracks, id, track)}

    state =
      if State.actor!(combat.state, combat.acting_enemy).hp > 0,
        do:
          Reactions.record(
            combat.state,
            Event.new(:enemy_turn_end, combat.acting_enemy, Quantity.literal(:count, 1))
          ),
        else: combat.state

    settle(%{combat | state: state, phase: :enemy_expiry}, trace, mode)
  end

  defp advance(%{phase: :enemy_expiry} = combat, trace, mode) do
    {state, expiry} = Spire.PowerChange.expire_after_end_turn(combat.state, combat.acting_enemy)
    {state, effects, bodies} = Spire.PowerChange.tick_enemy_action(state, combat.acting_enemy)

    rule = Program.sequence(Enum.reverse(bodies))

    result =
      if mode == :execute,
        do: Program.run(state, rule, combat: true, catalog: combat.catalog),
        else: Program.preview_transition(state, rule, combat: true, catalog: combat.catalog)

    continue(%{combat | phase: :enemy_next}, result, trace ++ expiry ++ effects, mode)
  end

  defp select_tracks(combat, state),
    do:
      Map.new(combat.enemy_rules, fn {id, pattern} ->
        {id, EnemyPattern.select(pattern, combat.enemy_tracks[id], state.die.face)}
      end)

  defp facing_rows(combat) do
    layout = combat.state.enemy_layout

    facing = Enum.map(facing_moves(combat), fn {id, _} -> layout.rows[id] end)

    rows =
      if Spire.Power.facing_role?(combat.state, combat.player, :choose_player_row) do
        for {id, pattern} <- combat.enemy_rules,
            Enum.any?(pattern.script ++ pattern.die_moves, & &1.facing),
            do: layout.rows[id]
      else
        facing
      end

    rows
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp facing_moves(combat) do
    for id <- combat.enemy_order,
        State.actor!(combat.state, id).hp > 0,
        move = EnemyPattern.move(combat.enemy_rules[id], combat.enemy_tracks[id]),
        move.facing,
        do: {id, move}
  end

  defp discardable(combat) do
    if Spire.Power.skips_end_turn_discard?(combat.state, combat.player),
      do: [],
      else: ordinary_discards(combat)
  end

  defp ordinary_discards(combat) do
    zones = State.zones!(combat.state, combat.player)

    Enum.reject(
      zones.hand,
      &(Catalog.card!(combat.catalog, combat.state, &1).retain or &1 in combat.end_protected or
          &1 in zones.retain_grants)
    )
  end

  defp track_end_turn(%{phase: :discard} = combat, id, result) do
    {state, trace} =
      case result do
        {state, trace} -> {state, trace}
        {:chance, state, trace, _effect} -> {state, trace}
      end

    caused =
      id in combat.ethereal_reactions or
        (id == :choice and combat.state.pending_choice.ethereal) or
        Enum.any?(trace, &match?(%{op: :move_card, reason: :ethereal}, &1))

    state =
      if state.pending_choice,
        do: %{state | pending_choice: %{state.pending_choice | ethereal: caused}},
        else: state

    old_ids = MapSet.new(combat.state.reactions.pending, & &1.id)

    new_ids =
      for pending <- state.reactions.pending,
          not MapSet.member?(old_ids, pending.id),
          do: pending.id

    descendants =
      Enum.reject(combat.ethereal_reactions, &(&1 == id)) ++ if(caused, do: new_ids, else: [])

    protected =
      Enum.reduce(trace, combat.end_protected, fn
        %{op: :draw, cards: cards}, copies when caused -> Enum.uniq(copies ++ cards)
        %{op: :move_card, from: :hand, card: copy}, copies -> List.delete(copies, copy)
        _, copies -> copies
      end)

    protected = Enum.filter(protected, &(&1 in State.zones!(state, combat.player).hand))

    updated = %{
      combat
      | end_protected: Enum.sort(protected),
        ethereal_reactions: Enum.sort(descendants)
    }

    case result do
      {_state, trace} -> wrap(updated, {state, trace})
      {:chance, _state, trace, effect} -> wrap(updated, {:chance, state, trace, effect})
    end
  end

  defp track_end_turn(combat, _id, result), do: wrap(combat, result)

  defp wrap(combat, {state, trace}), do: {%{combat | state: state}, trace}

  defp wrap(combat, {:chance, state, trace, effect}),
    do: {:chance, sync_summons(%{combat | state: state}), trace, effect}

  defp continue(combat, {state, results}, trace, mode),
    do: settle(%{combat | state: state}, trace ++ results, mode)

  defp continue(combat, {:chance, state, results, effect}, trace, _mode),
    do: {:chance, sync_summons(%{combat | state: state}), trace ++ results, effect}

  defp sync_summons(combat) do
    combat.state.summons
    |> Enum.reject(fn {id, _} -> Map.has_key?(combat.enemy_rules, id) end)
    |> Enum.sort_by(fn {_, entry} -> entry.index end)
    |> Enum.reduce(combat, fn {id, entry}, current ->
      pattern = entry.definition.pattern
      track = %EnemyTrack{}

      track =
        if current.state.die.face,
          do: EnemyPattern.select(pattern, track, current.state.die.face),
          else: track

      {before, [owner | after_owner]} =
        Enum.split_while(current.enemy_order, &(&1 != entry.owner))

      order =
        case entry.placement do
          :left ->
            before ++ [id, owner | after_owner]

          :right ->
            {right_summons, rest} =
              Enum.split_while(after_owner, fn other ->
                match?(%{owner: ^owner, placement: :right}, current.state.summons[other])
              end)

            before ++ [owner] ++ right_summons ++ [id | rest]
        end

      %{
        current
        | enemy_order: order,
          enemy_rules: Map.put(current.enemy_rules, id, pattern),
          enemy_tracks: Map.put(current.enemy_tracks, id, track)
      }
    end)
    |> sync_intent_jumps()
    |> sync_die_intents()
    |> EnemyIntent.sync()
  end

  defp sync_die_intents(%{state: %{die: %{locked: true, face: face}}} = combat) do
    tracks =
      Map.new(combat.enemy_tracks, fn {owner, track} ->
        {owner, EnemyPattern.reselect_die(combat.enemy_rules[owner], track, face)}
      end)

    %{combat | enemy_tracks: tracks}
  end

  defp sync_die_intents(combat), do: combat

  defp sync_intent_jumps(combat) do
    tracks =
      Enum.reduce(combat.state.enemy_jumps, combat.enemy_tracks, fn {owner, index}, tracks ->
        pattern = Map.fetch!(combat.enemy_rules, owner)
        track = %{Map.fetch!(tracks, owner) | forced_index: index}
        _ = EnemyPattern.validate_track!(pattern, track)

        track =
          if combat.state.die.face,
            do: EnemyPattern.select(pattern, track, combat.state.die.face),
            else: track

        Map.put(tracks, owner, track)
      end)

    %{combat | state: %{combat.state | enemy_jumps: %{}}, enemy_tracks: tracks}
  end
end
