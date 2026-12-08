defmodule Spire.Hits do
  @moduledoc "One hit group: shared attack modifiers and once-per-action status consumption."
  alias Spire.{AttackPlay, Effect, Event, Quantity, Reactions, Resolver, State}

  @weak_penalty 1
  @vulnerability_multiplier 2

  @doc "Public attack arithmetic for a hit group."
  def rules do
    %{
      additive_bonuses_before_status: true,
      weak_penalty: Quantity.mechanics(Quantity.literal(:damage, @weak_penalty)),
      vulnerable_multiplier:
        Quantity.mechanics(Quantity.literal(:count, @vulnerability_multiplier)),
      together: :cancel,
      token_consumption: :once_per_hit_group,
      zero_hit_declaration_consumes_tokens: true
    }
  end

  @doc false
  def capture_modifiers(state, source, kind \\ :ordinary) do
    attacker = State.actor!(state, source)

    %{
      strength: attacker.strength,
      weak: attacker.weak > 0,
      power_bonus: Spire.Power.hit_bonus(state, source, kind),
      stance_bonus:
        if(attacker.role == :player,
          do: Spire.Stance.rules(State.stance!(state, source)).hit_bonus,
          else: 0
        )
    }
  end

  def resolve(state, source, targets, amounts, count, options \\ []) do
    area = is_struct(targets, Spire.EnemySelection)

    targets =
      if is_struct(targets, Spire.EnemySelection),
        do: Spire.EnemySelection.resolve(state, targets),
        else: targets

    attacker = State.actor!(state, source)
    attack = AttackPlay.active?(state, source)
    state = AttackPlay.target(state, source, targets)
    kind = Keyword.get(options, :kind, :ordinary)

    modifiers =
      Keyword.get_lazy(options, :modifiers, fn -> capture_modifiers(state, source, kind) end)

    power_bonus = modifiers.power_bonus
    stance_bonus = modifiers.stance_bonus

    if attacker.hp == 0, do: raise(ArgumentError, "a dead actor cannot attack")
    count = Quantity.evaluate(count, state, Keyword.get(options, :catalog))
    values = Enum.map(amounts, &Quantity.evaluate(&1, state, Keyword.get(options, :catalog)))

    vulnerability =
      Keyword.get_lazy(options, :vulnerability, fn ->
        Map.new(targets, &{&1, State.actor!(state, &1).vulnerable > 0})
      end)

    waves = if area, do: [targets], else: Enum.map(targets, &[&1])

    steps =
      for _ <- List.duplicate(:repeat, count),
          value <- values,
          wave <- waves,
          do: {value, wave}

    # Zero hits still form a declared Attack, but generate no hit or damage facts.
    initial_targets =
      if count == 0,
        do: MapSet.new(Enum.filter(targets, &(State.actor!(state, &1).hp > 0))),
        else: MapSet.new()

    {state, trace, affected} =
      Enum.reduce_while(steps, {state, [], initial_targets}, fn {base, wave},
                                                                {state, trace, affected} ->
        if Keyword.get(options, :combat, false) and State.outcome(state) != :ongoing do
          {:halt, {state, trace, affected}}
        else
          living = Enum.filter(wave, &(State.actor!(state, &1).hp > 0))

          if living == [] do
            {:cont, {state, trace, affected}}
          else
            weak = modifiers.weak

            target_power_bonuses =
              Map.new(living, &{&1, Spire.Power.hit_bonus(state, source, kind, &1)})

            effects =
              Enum.map(living, fn target ->
                target_bonus = Spire.Power.incoming_hit_bonus(state, target)

                damage =
                  (base + modifiers.strength + stance_bonus + power_bonus + target_bonus +
                     Map.fetch!(target_power_bonuses, target))
                  |> modified(weak, Map.fetch!(vulnerability, target))
                  |> then(&Spire.Power.limit_hit(state, target, &1))

                Effect.damage_from(source, target, Quantity.literal(:damage, damage))
              end)

            {state, results} =
              if area do
                Resolver.resolve_batch(state, effects)
              else
                {next, result} = Resolver.resolve(state, hd(effects))
                {next, [Map.put(result, :reason, :hit_group)]}
              end

            state =
              Reactions.record_window(
                state,
                Enum.flat_map(results, fn result ->
                  ordinary = Event.from_hit(source, result)
                  if attack, do: ordinary ++ Event.from_attack_hit(source, result), else: ordinary
                end)
              )

            results =
              Enum.map(results, fn result ->
                Map.merge(result, %{
                  op: :hit,
                  kind: kind,
                  source: source,
                  base_amount: base,
                  strength_bonus: modifiers.strength,
                  stance_bonus: stance_bonus,
                  power_bonus: power_bonus + Map.fetch!(target_power_bonuses, result.target),
                  attacker_weak: weak,
                  target_vulnerable: Map.fetch!(vulnerability, result.target)
                })
              end)

            {:cont,
             {state, Enum.reverse(results, trace),
              Enum.reduce(living, affected, &MapSet.put(&2, &1))}}
          end
        end
      end)

    {state, cleanup} =
      if Keyword.get(options, :cleanup, true),
        do: cleanup(state, source, modifiers.weak, vulnerability, affected),
        else: {state, []}

    trace = Enum.reverse(trace)

    state =
      if Keyword.get(options, :cleanup, true),
        do: record_attack_damage(state, source, damage_totals(trace)),
        else: state

    {state, trace ++ cleanup}
  end

  @doc false
  def damage_totals(trace, totals \\ %{}) do
    for %{op: :hit, target: target, hp_lost: lost} <- trace, lost > 0, reduce: totals do
      totals -> Map.update(totals, target, lost, &(&1 + lost))
    end
  end

  @doc false
  def record_attack_damage(state, source, totals) do
    if map_size(totals) == 0 do
      state
    else
      events =
        Enum.map(Enum.sort(totals), fn {target, total} ->
          Event.new(:attack_hp_damage_dealt, source, Quantity.literal(:hp, total), nil, target)
        end)

      Reactions.record_window(state, events)
    end
  end

  defp modified(damage, true, true), do: damage
  defp modified(damage, true, false), do: max(0, damage - @weak_penalty)
  defp modified(damage, false, true), do: damage * @vulnerability_multiplier
  defp modified(damage, false, false), do: damage

  @doc false
  def cleanup(state, source, weak, vulnerability, affected) do
    if MapSet.size(affected) == 0 do
      {state, []}
    else
      {state, trace} =
        if weak do
          {next, result} =
            Resolver.resolve(state, Effect.remove_weak(source, Quantity.literal(:weak, 1)))

          {next, [Map.put(result, :reason, :hit_group)]}
        else
          {state, []}
        end

      Enum.reduce(Enum.sort(affected), {state, trace}, fn target, {state, trace} ->
        if Map.fetch!(vulnerability, target) do
          {next, result} =
            Resolver.resolve(
              state,
              Effect.remove_vulnerable(target, Quantity.literal(:vulnerable, 1))
            )

          {next, trace ++ [Map.put(result, :reason, :hit_group)]}
        else
          {state, trace}
        end
      end)
    end
  end
end
