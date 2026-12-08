defmodule Spire.Consequence do
  @moduledoc """
  Deterministic consequences of a legal action up to its next decision or resolution boundary.

  Results contain public joins, resolved resource changes, and structured boundary metadata.
  The raw execution trace and worker state stay outside the model interface.
  """
  alias Spire.{Combat, ModelObservation, Program, Reactions, Run}

  @actor_resources [
    :hp,
    :max_hp,
    :block,
    :energy,
    :gold,
    :strength,
    :weak,
    :vulnerable,
    :miracles
  ]
  @damage_ops [:damage, :hit]
  @status_ops [
    :gain_strength,
    :lose_strength,
    :apply_weak,
    :remove_weak,
    :apply_vulnerable,
    :remove_vulnerable,
    :apply_poison
  ]
  @target_ops @damage_ops ++
                @status_ops ++
                [
                  :gain_block,
                  :lose_block,
                  :lose_hp,
                  :heal,
                  :defeat_if_hp_at_most,
                  :gain_energy,
                  :lose_energy,
                  :spend_energy,
                  :gain_miracles,
                  :spend_miracles,
                  :gain_gold,
                  :lose_gold
                ]
  @event_fields [
    :op,
    :source,
    :amount,
    :kind,
    :base_amount,
    :strength_bonus,
    :stance_bonus,
    :power_bonus,
    :attacker_weak,
    :target_vulnerable,
    :hp_lost,
    :hp_gained,
    :hp_removed,
    :block_consumed,
    :block_gained,
    :block_lost,
    :energy_change,
    :tokens_cleared,
    :ignored_defeated_target,
    :defeated,
    :change,
    :reason
  ]

  @doc "Uses the same action values as Combat.legal_actions/1 and Run.legal_actions/1."
  def preview(%Combat{} = combat, action),
    do: combat |> preview_with_transition(action) |> elem(0)

  def preview(%Run{combat: %Combat{} = combat} = run, {:combat, action}),
    do: combat_features(combat, Run.preview_transition(run, {:combat, action}), action)

  def preview(%Run{} = run, action) do
    %{run: next} = result = Run.preview_transition(run, action)

    %{
      scope: :run,
      status: Map.get(result, :status, :resolved),
      boundary: boundary(result, next.items.state, []),
      phase: %{before: run.phase, after: next.phase},
      actors: actor_changes(run.items.state, next.items.state),
      carried_deck_size_delta: length(next.items.deck) - length(run.items.deck),
      relic_count_delta: length(next.items.order) - length(run.items.order),
      keys_gained: unordered(next.act_keys -- run.act_keys)
    }
  end

  @doc """
  Returns the public consequence and the private combat transition at its boundary.
  """
  def preview_with_transition(%Combat{} = combat, action) do
    result = Combat.preview_transition(combat, action)
    {combat_features(combat, result, action), result}
  end

  defp combat_features(before, %{combat: next} = result, action) do
    trace = expand_responses(result.trace)
    boundary = combat_boundary(result, next)
    old_ids = MapSet.new(before.state.reactions.pending, & &1.id)

    new_reactions = Enum.reject(next.state.reactions.pending, &MapSet.member?(old_ids, &1.id))

    queued =
      new_reactions
      |> Enum.chunk_by(& &1.batch)
      |> Enum.map(fn batch ->
        mechanics =
          Enum.map(batch, fn reaction ->
            ModelObservation.mechanics_with_history(
              Reactions.pending_mechanics(reaction),
              next.state.card_history
            )
          end)

        %{ordering: :unordered, multiplicities: Enum.frequencies(mechanics)}
      end)

    %{
      scope: :combat,
      status: boundary.kind,
      boundary: boundary,
      phase: %{before: before.phase, after: next.phase},
      outcome: outcome(next),
      actors: actor_changes(before.state, next.state),
      targets: target_changes(trace),
      poison_pool_remaining_delta: sum(before.state.poison) - sum(next.state.poison),
      stance: %{
        before: before.state.stances[before.player],
        after: next.state.stances[next.player]
      },
      shiv_delta: next.state.shivs[next.player] - before.state.shivs[before.player],
      shivs_gained: Enum.sum(for %{op: :gain_shivs, before: a, after: b} <- trace, do: b - a),
      shiv_overflow_count: Enum.sum(for %{op: :gain_shivs, overflow: n} <- trace, do: n),
      card_play_budget_delta:
        card_budget(next.state, next.player) - card_budget(before.state, before.player),
      card_play_budget_spent:
        Enum.sum(for %{op: :card_play_budget_spent, amount: n} <- trace, do: n),
      known_cards_drawn_count: Enum.sum(for %{op: :draw, drawn: n} <- trace, do: n),
      queued_reactions: %{ordering: :ordered, items: queued},
      queued_reaction_count: length(new_reactions),
      end_turn: end_turn(action, before, next, trace)
    }
  end

  defp actor_changes(before, next) do
    Map.new(next.actors, fn {id, actor} ->
      old = before.actors[id]

      delta =
        if old do
          Map.new(@actor_resources, fn resource ->
            {resource, Map.fetch!(actor, resource) - Map.fetch!(old, resource)}
          end)
        end

      poison = Map.get(next.poison, id, 0) - Map.get(before.poison, id, 0)
      {id, %{delta: delta, poison_delta: poison, alive: actor.hp > 0}}
    end)
  end

  defp target_changes(trace) do
    trace
    |> Enum.filter(&(&1.op in @target_ops))
    |> Enum.group_by(& &1.target, &Map.take(&1, @event_fields))
    |> Map.new(fn {target, events} -> {target, summarize(events)} end)
  end

  defp summarize(events) do
    damage = Enum.filter(events, &(&1.op in @damage_ops))
    block = Enum.filter(events, &(&1.op == :gain_block))
    capped = Enum.reject(block, & &1.ignored_defeated_target)

    %{
      effective_damage: total(damage, :amount),
      hit_count: Enum.count(damage, &(&1.op == :hit)),
      block_consumed: total(damage, :block_consumed),
      damage_hp_lost: total(damage, :hp_lost),
      direct_hp_lost: total(Enum.filter(events, &(&1.op == :lose_hp)), :hp_lost),
      hp_healed: total(events, :hp_gained),
      block_gained: total(block, :block_gained),
      block_discarded_from_grants: total(capped, :amount) - total(capped, :block_gained),
      energy_spent: -total(Enum.filter(events, &(&1.op == :spend_energy)), :energy_change),
      weak_consumed: consumed(events, :remove_weak),
      vulnerable_consumed: consumed(events, :remove_vulnerable),
      defeated: Enum.any?(events, &(Map.get(&1, :defeated, false) == true)),
      tokens_cleared:
        Enum.reduce(
          events,
          %{},
          &Map.merge(&2, Map.get(&1, :tokens_cleared, %{}), fn _, a, b -> a + b end)
        ),
      events: %{ordering: :ordered, items: events}
    }
  end

  defp total(events, key), do: Enum.sum(Enum.map(events, &Map.get(&1, key, 0)))

  defp consumed(events, op),
    do: -total(Enum.filter(events, &match?(%{op: ^op, reason: :hit_group}, &1)), :change)

  defp sum(values), do: values |> Map.values() |> Enum.sum()

  defp card_budget(state, owner) do
    powers = Map.get(state.powers, owner, %{})

    Enum.sum(
      for {_key, %{definition: %{restriction: %{op: :card_play_budget}}, stacks: n}} <- powers,
          do: n
    )
  end

  defp expand_responses(trace) do
    Enum.flat_map(trace, fn event ->
      draw_callbacks =
        Enum.flat_map(Map.get(event, :callbacks, []), &expand_responses(&1.effects))

      damage_responses = Enum.map(Map.get(event, :damage_responses, []), & &1.block)
      [event | draw_callbacks ++ damage_responses]
    end)
  end

  defp unordered(items), do: %{ordering: :unordered, items: MapSet.new(items)}

  defp combat_boundary(%{status: _} = result, combat), do: boundary(result, combat.state, [])

  defp combat_boundary(result, combat)
       when combat.phase in [:discard, :die_modify] or combat.state.reactions.pending != [],
       do: boundary(result, combat.state, Combat.legal_actions(combat))

  defp combat_boundary(result, combat), do: boundary(result, combat.state, [])

  defp boundary(%{status: :requires_chance, blocked_effect: effect}, state, _actions) do
    draw = if effect.op == :draw, do: effect, else: Map.get(effect, :pending_draw)
    remaining = draw_remaining(draw, state)
    boundary = %{kind: :requires_chance, op: effect.op, unknown_draws_remaining: remaining}

    case effect do
      %{op: op, outcomes: outcomes} when op in [:roll_die, :reroll_enemy_die] ->
        Map.put(boundary, :outcomes, outcomes)

      %{op: :apply_poison, pool_remaining: pool, amount_per_target: amount, targets: targets} ->
        Map.put(boundary, :allocation, %{
          pool_remaining: pool,
          amount_per_target: amount,
          targets: unordered(targets)
        })

      _ ->
        boundary
    end
  end

  defp boundary(%{status: :requires_resolution, blocked_effect: effect}, _state, _actions),
    do: %{kind: :requires_resolution, op: effect.op}

  defp boundary(%{status: :requires_choice}, %{pending_choice: nil}, _actions),
    do: %{kind: :requires_choice, op: :face_row}

  defp boundary(%{status: :requires_choice}, %{pending_choice: choice}, _actions),
    do: %{
      kind: :requires_choice,
      op: Program.mechanics(choice.spec).op,
      minimum: choice.minimum,
      maximum: choice.maximum
    }

  defp boundary(%{status: :requires_run_choice}, _state, _actions),
    do: %{kind: :requires_run_choice, op: :run_item}

  defp boundary(_result, _state, [{:reaction, _} | _]),
    do: %{kind: :requires_reaction, op: :reaction}

  defp boundary(_result, _state, [{:discard, _} | _]),
    do: %{kind: :requires_choice, op: :discard, minimum: 1, maximum: 1}

  defp boundary(_result, _state, [{:die_control, _, _} | _]),
    do: %{kind: :requires_choice, op: :die_control}

  defp boundary(_result, _state, _actions), do: %{kind: :resolved}

  defp draw_remaining(%{target: target, amount: %{op: :literal, value: requested}}, state)
       when is_binary(target) do
    zones = Map.fetch!(state.zones, target)
    min(requested, length(zones.draw) + length(zones.discard))
  end

  defp draw_remaining(_, _), do: nil

  defp outcome(%{phase: :lost}), do: :lost
  defp outcome(%{phase: phase}) when phase in [:combat_end, :won], do: :won
  defp outcome(_), do: :ongoing

  defp end_turn(:end_turn, before, next, trace) do
    player = before.player
    hp_before = before.state.actors[player].hp
    hp_after = next.state.actors[player].hp
    reset = Enum.find(trace, &(&1.op == :turn_reset))
    finished = not is_nil(reset) or outcome(next) != :ongoing
    hp_after_enemy_turn = if reset, do: reset.before.hp, else: hp_after

    %{
      reached_end_of_enemy_turn: finished,
      prefix_hp_delta: hp_after - hp_before,
      survives_enemy_turn: if(finished, do: hp_after_enemy_turn > 0),
      net_hp_loss_if_end_turn: if(finished, do: hp_before - hp_after_enemy_turn),
      ethereal_exhausts: Enum.count(trace, &match?(%{op: :move_card, reason: :ethereal}, &1))
    }
  end

  defp end_turn(_action, _before, _next, _trace), do: nil
end
