defmodule Spire.ModelObservation do
  @moduledoc """
  Public, structured model input. References are for joining entities or acting on a frame.
  Collections marked unordered have no positions. A bag retains duplicate mechanics.
  """
  alias Spire.{Actor, Combat, Poison, Relic, Run, RunEvent, RunRewards, Shivs, State}
  alias Spire.Content.BoardGame.Relics

  def observe(%State{} = state), do: state |> State.observe() |> project_state()

  def observe(%Combat{} = combat) do
    combat |> Combat.observe() |> project_combat()
  end

  def observe(%Run{} = run), do: project_run(run)

  @doc false
  def combat_action_pairs(%Combat{} = combat) do
    actions = Combat.legal_actions(combat)

    slots =
      if Enum.any?(actions, &uses_combat_slot?/1) do
        observation = %{
          state: State.observe(combat.state),
          player: combat.player,
          legal_actions: actions
        }

        action_slots(observation, activation_entries(observation))
      else
        %{}
      end

    actions |> Enum.map(&{action_ref(&1, slots), &1}) |> Enum.sort()
  end

  defp uses_combat_slot?({kind, _}) when kind in [:reaction, :use_relic, :activate_power],
    do: true

  defp uses_combat_slot?({:die_control, _, _}), do: true
  defp uses_combat_slot?(_action), do: false

  @doc "Translates a model action reference from the current frame to an engine action."
  def engine_action(%Combat{} = combat, {:reaction, slot}) when is_integer(slot) and slot >= 0 do
    id = combat.state |> State.observe() |> reaction_ids() |> Enum.fetch!(slot)
    {:reaction, id}
  end

  def engine_action(%Combat{} = combat, {kind, slot})
      when kind in [:use_relic, :activate_power] and is_integer(slot) and slot >= 0 do
    {{^kind, _} = action, _} =
      combat
      |> Combat.legal_actions()
      |> activation_entries(fn key ->
        entry = combat.state.powers[combat.player][key]
        State.observed_power(combat.state, combat.player, key, entry)
      end)
      |> Enum.fetch!(slot)

    action
  end

  def engine_action(%Combat{} = combat, {:die_control, slot, value})
      when is_integer(slot) and slot >= 0 do
    {id, _} = combat.state |> State.observe() |> die_control_entries() |> Enum.fetch!(slot)
    {:die_control, id, value}
  end

  def engine_action(%Combat{} = combat, {:choose_cards, copies}) do
    {:choose_cards, selection_order(combat.state.pending_choice.candidates, copies)}
  end

  def engine_action(%Run{} = run, {:item, {:choose_run_cards, copies}}) do
    {:item, {:choose_run_cards, selection_order(run.items.pending.candidates, copies)}}
  end

  def engine_action(%Run{} = run, {:claim_reward, :upgrade, {:choose_run_cards, copies}}) do
    candidates = RunRewards.upgrade_candidates(run.rewards, run.items)

    {:claim_reward, :upgrade, {:choose_run_cards, selection_order(candidates, copies)}}
  end

  def engine_action(%Run{combat: combat}, {:combat, action}),
    do: {:combat, engine_action(combat, action)}

  def engine_action(%Run{combat: combat} = run, {:combat_item, action}) do
    translated =
      if combat_item_action?(combat.state, action),
        do: engine_action(combat, action),
        else: elem(engine_action(run, {:item, action}), 1)

    {:combat_item, translated}
  end

  def engine_action(%Run{} = run, {kind, slot})
      when kind in [:event, :neow] and is_integer(slot) and slot >= 0,
      do: {kind, event_option_key(run, kind, slot)}

  def engine_action(%Run{} = run, {:event, slot, payment}) when is_integer(slot) and slot >= 0 do
    payment =
      case payment do
        {:relic, relic_slot} -> {:relic, Enum.fetch!(run.items.order, relic_slot)}
        other -> other
      end

    {:event, event_option_key(run, :event, slot), payment}
  end

  def engine_action(%Run{} = run, {:activate_relic, slot}) when is_integer(slot) and slot >= 0,
    do: {:activate_relic, Enum.fetch!(run.items.order, slot)}

  def engine_action(%Run{} = run, {:ignore_path, slot, room}) when is_integer(slot) and slot >= 0,
    do: {:ignore_path, Enum.fetch!(run.items.order, slot), room}

  def engine_action(%Run{} = run, {:item, {:die_control, slot, value}})
      when is_integer(slot) and slot >= 0 do
    {id, _} = run.items.state |> State.observe() |> die_control_entries() |> Enum.fetch!(slot)
    {:item, {:die_control, id, value}}
  end

  def engine_action(_state, action), do: action

  defp selection_order(candidates, copies) do
    indices = index_slots(candidates)
    Enum.sort_by(copies, &Map.get(indices, &1, length(candidates)))
  end

  defp event_option_key(run, kind, slot) do
    event = if kind == :event, do: run.event, else: run.opening

    event
    |> RunEvent.observe(run.items, run.character)
    |> Map.fetch!(:options)
    |> Enum.fetch!(slot)
    |> Map.fetch!(:key)
  end

  @doc false
  def project_run(%Run{} = run) do
    observation = Run.observe(run)
    combat = observation.combat
    slots = if combat, do: action_slots(combat, activation_entries(combat)), else: %{}

    slots =
      Map.merge(slots, %{
        event: option_slots(observation.event),
        neow: option_slots(observation.opening),
        relics: index_slots(run.items.order),
        combat_state: combat && combat.state,
        item_die_controls: observation.items.state |> die_control_entries() |> entry_slots()
      })

    observation
    |> Map.update!(:items, fn items ->
      items
      |> Map.update!(:state, &project_state/1)
      |> Map.update!(:deck, &unordered/1)
      |> Map.update!(:bottled, &project_bottled(&1, run.items.relics))
      # Run hooks dispatch in acquisition order. The same indices identify action sources.
      |> Map.update!(:relics, &ordered/1)
      |> Map.update!(:encounter_rewards, fn rewards ->
        wrap(rewards, [:unrevealed], &unordered/1)
      end)
      |> Map.update!(:pending, &project_offer/1)
      |> Map.update!(:legal_actions, fn actions ->
        unordered(Enum.map(actions, &item_action_ref(&1, slots)))
      end)
    end)
    |> Map.update!(:combat, &if(&1, do: project_combat(&1)))
    |> Map.update!(:map, fn map -> wrap(map, [:rooms, :paths], &unordered/1) end)
    |> Map.update!(:boss, &project_boss/1)
    |> Map.update!(:event, &project_event(&1, run.items.relics))
    |> Map.update!(:opening, &project_event(&1, run.items.relics))
    |> Map.update!(:shop, fn shop -> if shop, do: wrap(shop, [:stock], &ordered/1) end)
    |> Map.update!(:rewards, &project_rewards/1)
    |> wrap([:act_keys], &unordered/1)
    |> Map.update!(:legal_actions, &actions(&1, slots))
    |> mechanics()
  end

  defp project_bottled(associations, relics) when is_map(associations) do
    associations
    |> Enum.map(fn {key, copy} -> %{relic: relic_mechanics(key, relics), copy: copy} end)
    |> bag()
  end

  defp project_bottled(copies, _relics), do: unordered(copies)

  defp project_boss(nil), do: nil
  defp project_boss(boss), do: boss |> Map.delete(:key) |> wrap([:members], &ordered/1)

  defp project_rewards(rewards) do
    rewards
    |> Map.update!(:unrevealed, &unordered/1)
    |> Map.update!(:bonus_potions, &ordered/1)
    |> Map.update!(:revealed, &map_values(&1, fn offer -> project_offer(offer) end))
  end

  defp project_offer(nil), do: nil

  defp project_offer(offer) do
    offer
    |> wrap_present([:minimum, :maximum, :packs, :size], &literal(:count, &1))
    |> wrap_present([:cards, :sources], &ordered/1)
    |> wrap_present([:candidates, :targets, :decks], &unordered/1)
  end

  defp option_slots(nil), do: %{}
  defp option_slots(event), do: event.options |> Enum.map(& &1.key) |> index_slots()

  defp project_event(nil, _relics), do: nil

  defp project_event(event, relics) do
    stages = [event.stage | Enum.map(event.options, & &1.next_stage)]
    stage_slots = stages |> Enum.reject(&is_nil/1) |> Enum.uniq() |> index_slots()

    event
    |> Map.delete(:key)
    |> Map.put(:stage, Map.get(stage_slots, event.stage))
    |> Map.update!(:revealed_relic, &relic_mechanics(&1, relics))
    |> Map.update!(:revealed_cards, &ordered/1)
    |> Map.update!(:options, fn options ->
      unordered(
        Map.new(Enum.with_index(options), fn {option, slot} ->
          {slot, project_event_option(option, stage_slots, relics)}
        end)
      )
    end)
  end

  defp project_event_option(option, stage_slots, relics) do
    effects =
      Enum.map(option.effects, fn rule ->
        rule
        |> Map.update!(:relic, &relic_mechanics(&1, relics))
        |> Map.update!(:rarities, &unordered/1)
      end)

    option
    |> Map.delete(:key)
    |> Map.update!(:stage, &Map.fetch!(stage_slots, &1))
    |> Map.update!(:next_stage, &Map.get(stage_slots, &1))
    |> update_in([:requirements, :die_faces], &unordered/1)
    |> Map.put(:effects, ordered(effects))
  end

  defp relic_mechanics(nil, _relics), do: nil
  defp relic_mechanics(%Relic{} = relic, _relics), do: Relic.mechanics(relic)

  defp relic_mechanics(key, relics) do
    case Map.fetch(relics, key) do
      {:ok, %{relic: relic}} ->
        Relic.mechanics(relic)

      :error ->
        if relic = Relics.all()[key], do: Relic.mechanics(relic), else: %{op: :unresolved_relic}
    end
  end

  @doc false
  def project_combat(observation) do
    activations = activation_entries(observation)
    slots = action_slots(observation, activations)

    observation
    |> Map.put(
      :activation_sources,
      Map.new(activations, fn {action, power} -> {action_ref(action, slots), power} end)
    )
    |> Map.put(:combat_rules, %{
      hits: Spire.Hits.rules(),
      block_reset: %{player: :start_turn, enemy: :enemy_reset},
      trigger_usage: :on_queue,
      trigger_window_stats: :before_evaluation
    })
    |> Map.put(:state, project_state(observation.state, observation.end_protected))
    |> Map.drop([:end_protected])
    |> Map.update!(
      :ethereal_reactions,
      &unordered(Enum.map(&1, fn id -> Map.fetch!(slots.reactions, id) end))
    )
    |> Map.update!(:legal_actions, &actions(&1, slots))
    |> Map.update!(:enemy_order, &ordered/1)
    |> Map.update!(:remaining_enemies, &ordered/1)
    |> Map.update!(:pending_intents, &ordered/1)
    |> mechanics()
  end

  defp project_state(observation, end_protected \\ []) do
    history = history_slots(observation.card_history)
    die_controls = die_control_entries(observation)
    die_slots = entry_slots(die_controls)

    visible =
      for zones <- Map.values(observation.zones),
          zone <- [
            :hand,
            :discard,
            :exhaust,
            :supply,
            :playing,
            :powers,
            :scry,
            :attached,
            :known_top,
            :known_draw
          ],
          copy <- Map.fetch!(zones, zone),
          do: copy

    observation
    |> Map.put(:resource_caps, %{
      actors: Map.new(observation.actors, fn {id, actor} -> {id, Actor.resource_caps(actor)} end),
      shivs_per_player: Shivs.capacity(),
      shared_poison: Poison.capacity()
    })
    |> Map.update!(
      :actors,
      fn actors ->
        map_values(actors, fn actor ->
          actor |> wrap([:orbs], &bag/1) |> wrap([:enemy_traits], &unordered/1)
        end)
      end
    )
    |> Map.update!(:enemy_layout, fn layout -> wrap(layout, [:bosses], &unordered/1) end)
    |> Map.update!(:zones, &map_values(&1, fn zones -> project_zones(zones, end_protected) end))
    |> Map.update!(:card_copies, fn copies ->
      copies
      |> Map.take(visible)
      |> map_values(fn copy ->
        {id, copy} = Map.pop(copy, :history)
        if id, do: Map.put(copy, :history_slot, Map.get(history, id)), else: copy
      end)
    end)
    |> Map.update!(
      :card_attachments,
      &map_values(&1, fn attachment -> Map.delete(attachment, :id) end)
    )
    |> Map.update!(:card_history, &ordered_history/1)
    |> Map.update!(
      :powers,
      &map_values(&1, fn powers ->
        powers
        |> Enum.map(fn {key, power} ->
          Map.put(power, :source_kind, Spire.PowerChange.source_kind(key))
        end)
        |> bag()
      end)
    )
    |> Map.put(
      :die_controls,
      unordered(Map.new(die_controls, fn {id, rule} -> {Map.fetch!(die_slots, id), rule} end))
    )
    |> put_in([:die, :pending], Map.get(die_slots, observation.die.pending))
    |> Map.delete(:die_control_uses)
    |> Map.update!(:reactions, &project_reactions(&1, observation.card_history))
    |> Map.update!(:hp_loss_guards, fn guards ->
      map_values(guards, fn entries ->
        entries
        |> Enum.map(&Map.update!(&1, :remaining, fn amount -> literal(:count, amount) end))
        |> ordered()
      end)
    end)
    |> Map.update!(:pending_choice, &project_choice/1)
    |> Map.update!(:play_stack, &ordered/1)
    |> Map.update!(:reaction_continuations, &ordered/1)
    |> Map.update!(:potions, fn inventories ->
      map_values(inventories, fn inventory -> wrap(inventory, [:items], &ordered/1) end)
    end)
    |> Map.update!(:potion_offers, &map_values(&1, fn offers -> ordered(offers) end))
    |> Map.update!(:escaped, &unordered/1)
    |> Map.update!(:regrowing, &unordered/1)
    |> Map.update!(:death_arrivals, &unordered/1)
    |> mechanics_with_history(observation.card_history)
  end

  defp history_slots(history),
    do: history |> Enum.map(& &1.id) |> Enum.with_index() |> Map.new()

  @doc false
  def mechanics_with_history(value, history),
    do: value |> rebase_history(history_slots(history)) |> mechanics()

  defp rebase_history(%{op: :play_history_card_copy, history_id: id} = rule, slots),
    do: rule |> Map.delete(:history_id) |> Map.put(:history_slot, Map.get(slots, id))

  defp rebase_history(%MapSet{} = set, slots), do: MapSet.new(set, &rebase_history(&1, slots))
  defp rebase_history(%_{} = value, _slots), do: value

  defp rebase_history(%{multiplicities: entries} = bag, slots) do
    counts =
      Enum.reduce(entries, %{}, fn {rule, count}, acc ->
        Map.update(acc, rebase_history(rule, slots), count, &(&1 + count))
      end)

    %{bag | multiplicities: counts}
  end

  defp rebase_history(value, slots) when is_map(value),
    do: map_values(value, &rebase_history(&1, slots))

  defp rebase_history(value, slots) when is_list(value),
    do: Enum.map(value, &rebase_history(&1, slots))

  defp rebase_history(value, _slots), do: value

  defp ordered_history(history) do
    ordered(
      Enum.map(Enum.with_index(history), fn {entry, slot} ->
        entry |> Map.delete(:id) |> Map.put(:slot, slot)
      end)
    )
  end

  defp project_zones(zones, end_protected) do
    hand =
      Map.new(zones.hand, fn copy ->
        {copy,
         %{
           retained: copy in zones.retained,
           retain_granted: copy in zones.retain_grants,
           end_protected: copy in end_protected,
           free_cost: copy in zones.free_grants,
           cost_discount: Map.get(zones.cost_discounts, copy, literal(:energy, 0))
         }}
      end)

    zones
    |> Map.drop([:retained, :retain_grants, :free_grants, :cost_discounts])
    |> Map.put(:hand, %{ordering: :unordered, items: hand})
    # Claw reads the top discard. Earlier positions do not label cards in the model.
    |> Map.put(:discard_top, List.last(zones.discard))
    |> wrap([:discard, :exhaust, :powers, :supply, :attached, :known_draw], &unordered/1)
    |> wrap([:known_top, :playing, :scry], &ordered/1)
  end

  defp project_reactions(reactions, history) do
    slots = index_slots(reaction_ids(%{reactions: reactions, card_history: history}))

    triggers =
      for {id, rule} <- reactions.triggers do
        %{
          rule: rule,
          one_shot: id in reactions.one_shots,
          turn_uses_remaining: remaining(rule.max_per_turn, reactions.turn_uses, id),
          combat_uses_remaining: remaining(rule.max_per_combat, reactions.combat_uses, id)
        }
      end

    batches =
      reactions.pending
      |> Enum.chunk_by(& &1.batch)
      |> Enum.map(fn batch ->
        batch
        |> Enum.map(fn reaction ->
          reaction
          |> Map.take([:body, :condition])
          |> Map.put(:slot, Map.fetch!(slots, reaction.id))
        end)
        |> unordered()
      end)

    %{triggers: bag(triggers), pending: ordered(batches)}
  end

  defp project_choice(nil), do: nil

  defp project_choice(choice) do
    choice
    |> Map.update!(:minimum, &literal(:count, &1))
    |> Map.update!(:maximum, &literal(:count, &1))
    |> Map.update!(:continuation, &ordered/1)
    |> Map.update!(:candidates, fn candidates ->
      if choice.spec.op in [:scry, :choose_option],
        do: ordered(candidates),
        else: unordered(candidates)
    end)
  end

  defp remaining(nil, _uses, _id), do: nil
  defp remaining(limit, uses, id), do: literal(:count, max(0, limit - Map.get(uses, id, 0)))

  defp reaction_ids(state) do
    state.reactions.pending
    |> Enum.sort_by(fn reaction ->
      visible =
        reaction |> Map.take([:body, :condition]) |> mechanics_with_history(state.card_history)

      {reaction.batch, visible, reaction.id}
    end)
    |> Enum.map(& &1.id)
  end

  defp activation_entries(observation) do
    activation_entries(
      observation.legal_actions,
      &observation.state.powers[observation.player][&1]
    )
  end

  defp activation_entries(actions, power) do
    # Engine keys break ties only between sources with identical visible mechanics.
    for {kind, key} = action <- actions, kind in [:use_relic, :activate_power] do
      {action, power.(key)}
    end
    |> Enum.sort_by(fn {{kind, key}, power} -> {kind, power, key} end)
  end

  defp die_control_entries(state) do
    # Keep the pending slot stable among otherwise identical controls when one is renamed.
    Enum.map(state.die_controls, fn {id, rule} ->
      {id, Map.put(rule, :uses_remaining, remaining(rule.max_uses, state.die_control_uses, id))}
    end)
    |> Enum.sort_by(fn {id, rule} -> {rule, id == state.die.pending, id} end)
  end

  defp entry_slots(entries),
    do: entries |> Enum.map(&elem(&1, 0)) |> index_slots()

  defp index_slots(keys), do: keys |> Enum.with_index() |> Map.new()

  defp action_slots(observation, activations) do
    %{
      reactions: index_slots(reaction_ids(observation.state)),
      activations: entry_slots(activations),
      die_controls: observation.state |> die_control_entries() |> entry_slots()
    }
  end

  defp actions(actions, slots), do: unordered(Enum.map(actions, &action_ref(&1, slots)))

  defp action_ref({:reaction, id}, slots), do: {:reaction, Map.fetch!(slots.reactions, id)}

  defp action_ref({kind, _} = action, slots) when kind in [:use_relic, :activate_power],
    do: {kind, Map.fetch!(slots.activations, action)}

  defp action_ref({:die_control, id, value}, slots),
    do: {:die_control, Map.fetch!(slots.die_controls, id), value}

  defp action_ref({:combat, action}, slots), do: {:combat, action_ref(action, slots)}

  defp action_ref({:combat_item, action}, slots) do
    reference =
      if combat_item_action?(slots.combat_state, action),
        do: action_ref(action, slots),
        else: item_action_ref(action, slots)

    {:combat_item, reference}
  end

  defp action_ref({kind, key}, slots) when kind in [:event, :neow],
    do: {kind, Map.fetch!(slots[kind], key)}

  defp action_ref({:event, key, payment}, slots) do
    payment =
      case payment do
        {:relic, key} -> {:relic, Map.fetch!(slots.relics, key)}
        other -> other
      end

    {:event, Map.fetch!(slots.event, key), payment}
  end

  defp action_ref({:activate_relic, key}, slots),
    do: {:activate_relic, Map.fetch!(slots.relics, key)}

  defp action_ref({:ignore_path, key, room}, slots),
    do: {:ignore_path, Map.fetch!(slots.relics, key), room}

  defp action_ref({:item, action}, slots), do: {:item, item_action_ref(action, slots)}
  defp action_ref({:choose_cards, copies}, _slots), do: {:choose_cards, Enum.sort(copies)}

  defp action_ref({:claim_reward, :upgrade, {:choose_run_cards, copies}}, slots),
    do: {:claim_reward, :upgrade, item_action_ref({:choose_run_cards, copies}, slots)}

  defp action_ref(action, _slots), do: action

  defp combat_item_action?(_state, {kind, _})
       when kind in [
              :reaction,
              :choose_cards,
              :choose_scry_discards,
              :choose_option,
              :choose_enemy,
              :choose_player,
              :choose_shiv_overflow
            ],
       do: true

  defp combat_item_action?(state, {:die_control, _, _}),
    do: state.pending_choice != nil or state.reactions.pending != []

  defp combat_item_action?(_state, _action), do: false

  defp item_action_ref({:die_control, id, value}, slots),
    do: {:die_control, Map.fetch!(slots.item_die_controls, id), value}

  defp item_action_ref({:choose_run_cards, copies}, _slots),
    do: {:choose_run_cards, Enum.sort(copies)}

  defp item_action_ref(action, _slots), do: action

  @doc "Normalize rule parameters for models while keeping worker schemas independent."
  def mechanics(%{ordering: :unordered, items: %MapSet{} = entries} = collection),
    do: %{collection | items: MapSet.new(entries, &mechanics/1)}

  def mechanics(%{ordering: :unordered, multiplicities: entries} = collection) do
    counts =
      Enum.reduce(entries, %{}, fn {rule, count}, acc ->
        Map.update(acc, mechanics(rule), count, &(&1 + count))
      end)

    %{collection | multiplicities: counts}
  end

  def mechanics(%{event: _, max_per_turn: _, max_per_combat: _} = rule) do
    rule
    |> wrap([:max_per_turn, :max_per_combat], &literal(:count, &1))
    |> map_values(&mechanics/1)
  end

  def mechanics(%{mode: _, delta: _, max_uses: _, condition: _} = rule) do
    rule
    |> Map.update!(:delta, &literal(:die_step, &1))
    |> Map.update!(:max_uses, &literal(:count, &1))
    |> map_values(&mechanics/1)
  end

  def mechanics(%{intrinsic: triggers, on_scry_discard: scry, on_draw: draw, tags: tags} = card)
      when is_list(triggers) do
    queued = Enum.map(triggers, &Map.put(&1, :timing, :queued))

    inline =
      for {event, body} <- [scry_discard: scry, card_drawn: draw],
          body,
          do: %{event: event, timing: :inline, body: body}

    card
    |> Map.drop([:on_scry_discard, :on_draw])
    |> Map.put(:intrinsic, bag(queued ++ inline))
    |> Map.put(:tags, unordered(tags))
    |> map_values(&mechanics/1)
  end

  def mechanics(%{op: :card_play_budget, exempt_tags: tags} = rule) when is_list(tags),
    do:
      %{rule | exempt_tags: unordered(tags)}
      |> Map.put(:persists_at_zero, true)
      |> map_values(&mechanics/1)

  def mechanics(%{
        op: :gt,
        arguments: [%{op: :played_card, resource: :retained_last_turn}, %{op: :literal, value: 0}]
      }),
      do: %{op: :played_card_retained}

  def mechanics(%{op: :scale, unit: unit, input: %{op: :as, input: input}} = rule) do
    inner = %{rule | unit: input.unit, input: input}
    %{op: :as, unit: unit, input: mechanics(inner)}
  end

  def mechanics(%{op: :choose_cards, maximum: %{op: :literal, value: 1}} = rule),
    do: rule |> Map.put(:timing, :sequential) |> map_values(&mechanics/1)

  def mechanics(%{op: :subtract, floor: floor} = rule) when is_integer(floor),
    do: rule |> Map.put(:floor, literal(rule.unit, floor)) |> map_values(&mechanics/1)

  def mechanics(%{op: :scale, factor: factor} = rule) when is_integer(factor),
    do: rule |> Map.put(:factor, literal(:count, factor)) |> map_values(&mechanics/1)

  def mechanics(%{faces: faces, intent: _, branches: _} = move)
      when is_list(faces) and not is_map_key(move, :face_probability) do
    move
    |> Map.put(:faces, for(face <- 1..6, do: face in faces))
    |> Map.put(:face_probability, %{favorable: length(faces), total: 6})
    |> Map.replace!(:branches, ordered(move.branches))
    |> map_values(&mechanics/1)
  end

  def mechanics(%{op: :sequence, effects: effects} = rule) when is_list(effects),
    do: map_values(%{rule | effects: ordered(effects)}, &mechanics/1)

  def mechanics(%{run_hooks: hooks} = relic) when is_list(hooks) do
    hooks = Enum.map(hooks, fn hook -> wrap(hook, [:effects], &ordered/1) end)
    map_values(%{relic | run_hooks: ordered(hooks)}, &mechanics/1)
  end

  def mechanics(%{script: script, die_moves: die_moves} = rule) when is_list(script),
    do: map_values(%{rule | script: ordered(script), die_moves: ordered(die_moves)}, &mechanics/1)

  def mechanics(%{blocked_gains: gains} = rule) when is_list(gains) do
    rule
    |> wrap_present([:blocked_gains], &unordered/1)
    |> wrap_present(
      [:triggers, :turn_bonuses, :reset_retention, :card_bonuses, :hit_bonuses, :orb_modifiers],
      &bag/1
    )
    |> wrap_present([:card_rules, :death_arrival], &ordered/1)
    |> map_values(&mechanics/1)
  end

  def mechanics(%{starting_hp: _, pattern: _, traits: traits} = rule) when is_list(traits),
    do: rule |> Map.put(:traits, unordered(traits)) |> map_values(&mechanics/1)

  def mechanics(%{op: :summon_enemy, roster: roster, selection: selection} = rule)
      when is_list(roster) do
    roster = if selection == :ordered, do: ordered(roster), else: bag(roster)
    rule |> Map.put(:roster, roster) |> map_values(&mechanics/1)
  end

  def mechanics(%{heal: _, next_index: _, clear: statuses} = rule) when is_list(statuses),
    do: rule |> Map.put(:clear, unordered(statuses)) |> map_values(&mechanics/1)

  def mechanics(%_{} = value), do: value
  def mechanics(value) when is_map(value), do: map_values(value, &mechanics/1)
  def mechanics(value) when is_list(value), do: Enum.map(value, &mechanics/1)

  def mechanics(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> mechanics() |> List.to_tuple()

  def mechanics(value), do: value

  defp literal(_unit, nil), do: nil
  defp literal(unit, value) when is_integer(value), do: %{op: :literal, unit: unit, value: value}
  defp literal(_unit, value), do: value

  defp wrap(map, keys, transform), do: Enum.reduce(keys, map, &Map.update!(&2, &1, transform))

  defp wrap_present(map, keys, transform),
    do: wrap(map, Enum.filter(keys, &Map.has_key?(map, &1)), transform)

  defp map_values(map, transform),
    do: Map.new(map, fn {key, value} -> {key, transform.(value)} end)

  defp ordered(items), do: %{ordering: :ordered, items: items}
  defp unordered(items) when is_list(items), do: %{ordering: :unordered, items: MapSet.new(items)}
  defp unordered(items) when is_map(items), do: %{ordering: :unordered, items: items}
  defp bag(items), do: %{ordering: :unordered, multiplicities: Enum.frequencies(items)}
end
