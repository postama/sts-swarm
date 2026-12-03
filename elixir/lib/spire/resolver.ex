defmodule Spire.Resolver do
  @moduledoc "Exact atomic resolution and its consequences use a single execution path."
  alias Spire.{Actor, Die, Draw, Effect, Event, HpLossGuard, Quantity, Reactions, State, Status}

  def resolve(%State{} = state, %Effect{} = effect, options \\ []) do
    {state, consequence} =
      if effect.op == :draw,
        do: Draw.resolve(state, effect, options),
        else: apply_effect(state, effect)

    state =
      state |> Spire.EnemyArrival.reserve(consequence) |> Spire.EnemyRegrowth.reserve(consequence)

    state = Reactions.record_all(state, Event.from_consequence(consequence))
    {Spire.PowerChange.retire_defeated(state, consequence), consequence}
  end

  @doc false
  def resolve_batch(%State{} = state, effects) when is_list(effects) do
    unless Enum.all?(
             effects,
             &(is_struct(&1, Effect) and &1.op not in [:draw, :roll_die, :reroll_enemy_die])
           ),
           do: raise(ArgumentError, "resource batches cannot contain draw or random effects")

    {results, next} =
      Enum.map_reduce(effects, state, fn effect, current ->
        {after_effect, result} = apply_effect(current, effect)

        next =
          after_effect
          |> Spire.EnemyArrival.reserve(result)
          |> Spire.EnemyRegrowth.reserve(result)

        {result, next}
      end)

    events = Enum.flat_map(results, &Event.from_consequence/1)
    next = if events == [], do: next, else: Reactions.record_window(next, events)
    next = Enum.reduce(results, next, &Spire.PowerChange.retire_defeated(&2, &1))
    {next, results}
  end

  defp apply_effect(
         %State{} = state,
         %Effect{op: :damage, amount: %Quantity{unit: :damage}} = effect
       ) do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)

    amount =
      if effect.source,
        do: Spire.Power.limit_outgoing_damage(state, effect.source, amount),
        else: amount

    blocked = min(before.block, amount)

    {state, after_actor, hp_lost, prevention} =
      lose_hp(state, effect.target, before, amount - blocked)

    after_actor = %{after_actor | block: before.block - blocked}
    {after_actor, cleared} = Actor.finish_hp_change(before, after_actor)
    cleared = Spire.Poison.cleared_tokens(state, effect.target, after_actor, cleared)
    state = State.put_actor(state, effect.target, after_actor)

    consequence = %{
      op: :damage,
      target: effect.target,
      amount: amount,
      block_consumed: blocked,
      tokens_cleared: cleared,
      hp_lost: hp_lost,
      defeated: before.hp > 0 and after_actor.hp == 0,
      before: Map.from_struct(before),
      after: Map.from_struct(after_actor)
    }

    consequence =
      if effect.source, do: Map.put(consequence, :source, effect.source), else: consequence

    {state, consequence} = block_after_damage(state, consequence)
    {state, add_hp_loss_response(consequence, prevention)}
  end

  defp apply_effect(state, %Effect{op: :apply_poison, amount: %Quantity{unit: :poison}} = effect),
    do: Spire.Poison.apply(state, effect)

  defp apply_effect(
         state,
         %Effect{op: :defeat_if_hp_at_most, amount: %Quantity{unit: :hp}} = effect
       ) do
    before = State.actor!(state, effect.target)
    unless before.role == :enemy, do: raise(ArgumentError, "threshold defeat targets enemies")
    threshold = Quantity.evaluate(effect.amount, state)
    lethal = before.hp > 0 and before.hp <= threshold

    {state, after_actor, recovery} =
      if lethal,
        do: Spire.EnemyRecovery.attempt(state, effect.target, %{before | hp: 0}),
        else: {state, before, nil}

    {after_actor, cleared} = Actor.finish_hp_change(before, after_actor)
    cleared = Spire.Poison.cleared_tokens(state, effect.target, after_actor, cleared)

    result = %{
      op: :defeat_if_hp_at_most,
      target: effect.target,
      threshold: threshold,
      defeated: lethal and after_actor.hp == 0,
      hp_removed: if(lethal, do: before.hp, else: 0),
      hp_lost: 0,
      block_consumed: 0,
      tokens_cleared: cleared,
      before: Map.from_struct(before),
      after: Map.from_struct(after_actor)
    }

    {State.put_actor(state, effect.target, after_actor),
     add_hp_loss_response(result, recovery && {:recovered, recovery})}
  end

  defp apply_effect(
         %State{} = state,
         %Effect{op: :gain_block, amount: %Quantity{unit: :block}} = effect
       ) do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)

    ignored = before.role == :enemy and before.hp == 0

    block =
      cond do
        ignored -> before.block
        before.role == :player -> min(20, before.block + amount)
        true -> before.block + amount
      end

    after_actor = %{before | block: block}

    {State.put_actor(state, effect.target, after_actor),
     %{
       op: :gain_block,
       target: effect.target,
       amount: amount,
       block_gained: block - before.block,
       ignored_defeated_target: ignored,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end

  defp apply_effect(
         %State{} = state,
         %Effect{op: :lose_block, amount: %Quantity{unit: :block}} = effect
       ) do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)
    lost = min(before.block, amount)
    after_actor = %{before | block: before.block - lost}

    {State.put_actor(state, effect.target, after_actor),
     %{
       op: :lose_block,
       target: effect.target,
       amount: amount,
       block_lost: lost,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end

  defp apply_effect(
         %State{} = state,
         %Effect{op: :lose_hp, amount: %Quantity{unit: :hp}} = effect
       ) do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)
    {state, after_actor, hp_lost, prevention} = lose_hp(state, effect.target, before, amount)
    {after_actor, cleared} = Actor.finish_hp_change(before, after_actor)
    cleared = Spire.Poison.cleared_tokens(state, effect.target, after_actor, cleared)

    consequence = %{
      op: :lose_hp,
      target: effect.target,
      amount: amount,
      hp_lost: hp_lost,
      block_consumed: 0,
      tokens_cleared: cleared,
      defeated: before.hp > 0 and after_actor.hp == 0,
      before: Map.from_struct(before),
      after: Map.from_struct(after_actor)
    }

    {State.put_actor(state, effect.target, after_actor),
     add_hp_loss_response(consequence, prevention)}
  end

  defp apply_effect(state, %Effect{op: op, amount: %Quantity{unit: :gold}} = effect)
       when op in [:gain_gold, :lose_gold] do
    before = State.actor!(state, effect.target)
    unless before.role == :player, do: raise(ArgumentError, "only players can gain Gold")
    requested = Quantity.evaluate(effect.amount, state)

    gained =
      case op do
        :gain_gold ->
          if Spire.Power.blocks_gain?(state, effect.target, :gold),
            do: 0,
            else: min(Actor.gold_cap() - before.gold, requested)

        :lose_gold ->
          -min(before.gold, requested)
      end

    after_actor = %{before | gold: before.gold + gained}
    resource_change = if op == :gain_gold, do: {:gold_gained, gained}, else: {:gold_lost, -gained}

    {State.put_actor(state, effect.target, after_actor),
     %{
       elem(resource_change, 0) => elem(resource_change, 1),
       op: op,
       target: effect.target,
       amount: requested,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end

  defp apply_effect(%State{} = state, %Effect{op: :heal, amount: %Quantity{unit: :hp}} = effect) do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)
    hp = min(before.max_hp, before.hp + amount)
    after_actor = %{before | hp: hp}

    {State.put_actor(state, effect.target, after_actor),
     %{
       op: :heal,
       target: effect.target,
       amount: amount,
       hp_gained: hp - before.hp,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end

  defp apply_effect(state, %Effect{op: op, amount: %Quantity{unit: :count}} = effect)
       when op in [:gain_miracles, :spend_miracles] do
    before = State.actor!(state, effect.target)
    unless before.role == :player, do: raise(ArgumentError, "only players hold Miracles")
    amount = Quantity.evaluate(effect.amount, state)

    count =
      case op do
        :gain_miracles -> min(5, before.miracles + amount)
        :spend_miracles when amount <= before.miracles -> before.miracles - amount
        :spend_miracles -> raise ArgumentError, "insufficient Miracles"
      end

    after_actor = %{before | miracles: count}

    {State.put_actor(state, effect.target, after_actor),
     %{
       op: op,
       target: effect.target,
       amount: amount,
       change: count - before.miracles,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end

  defp apply_effect(%State{} = state, %Effect{op: op, amount: %Quantity{unit: :energy}} = effect)
       when op in [:gain_energy, :spend_energy, :lose_energy] do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)

    energy =
      case op do
        :gain_energy -> min(6, before.energy + amount)
        :lose_energy -> max(0, before.energy - amount)
        :spend_energy when before.energy >= amount -> before.energy - amount
        :spend_energy -> raise ArgumentError, "insufficient Energy for payment"
      end

    after_actor = %{before | energy: energy}

    {State.put_actor(state, effect.target, after_actor),
     %{
       op: op,
       target: effect.target,
       amount: amount,
       energy_change: energy - before.energy,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end

  defp apply_effect(
         %State{} = state,
         %Effect{op: :draw, amount: %Quantity{unit: :count}} = effect
       ),
       do: Draw.resolve(state, effect)

  defp apply_effect(%State{} = state, %Effect{op: op} = effect)
       when op in [
              :gain_strength,
              :lose_strength,
              :apply_weak,
              :remove_weak,
              :apply_vulnerable,
              :remove_vulnerable
            ],
       do: Status.resolve(state, effect)

  defp apply_effect(
         %State{} = state,
         %Effect{op: :roll_die, amount: %Quantity{expression: {:literal, 6}}} = effect
       ) do
    _ = State.actor!(state, effect.target)
    if state.die.locked, do: raise(ArgumentError, "the round die is locked")
    {die, rng} = Die.roll(state.rng)
    {%{state | die: die, rng: rng}, %{op: :roll_die, target: effect.target, face: die.face}}
  end

  defp apply_effect(state, %Effect{op: :reroll_enemy_die} = effect) do
    _ = State.actor!(state, effect.target)

    unless state.die.locked,
      do: raise(ArgumentError, "enemy die reroll requires a locked round die")

    {rolled, rng} = Die.roll(state.rng)
    die = %{state.die | face: rolled.face}

    result = %{
      op: :reroll_enemy_die,
      target: effect.target,
      previous_face: state.die.face,
      face: die.face
    }

    {%{state | die: die, rng: rng}, result}
  end

  def chance(%Effect{op: op} = effect) when op in [:roll_die, :reroll_enemy_die],
    do: Map.put(Effect.mechanics(effect), :outcomes, Die.outcomes())

  def chance(%Effect{} = effect), do: Effect.mechanics(effect)

  def uncertain?(state, %Effect{op: :roll_die} = effect) do
    _ = State.actor!(state, effect.target)
    if state.die.locked, do: raise(ArgumentError, "the round die is locked")
    true
  end

  def uncertain?(state, %Effect{op: :reroll_enemy_die} = effect) do
    _ = State.actor!(state, effect.target)

    unless state.die.locked,
      do: raise(ArgumentError, "enemy die reroll requires a locked round die")

    true
  end

  def uncertain?(state, %Effect{op: :draw} = effect), do: Draw.uncertain?(state, effect)
  def uncertain?(_state, %Effect{}), do: false

  @doc "Exact consequences for public deterministic effects; hidden draws return a chance boundary."
  def preview(%State{} = state, %Effect{op: :draw} = effect) do
    case Draw.preview_transition(state, effect) do
      {_next, [result]} ->
        result

      {:chance, _next, [], blocked} ->
        %{status: :requires_chance, effect: blocked}

      {:chance, next, [result], blocked} ->
        %{
          status: :requires_chance,
          effect: blocked,
          known_prefix: result,
          observation: State.observe(next)
        }
    end
  end

  def preview(%State{} = state, %Effect{} = effect) do
    if uncertain?(state, effect) do
      %{status: :requires_chance, effect: chance(effect)}
    else
      {_state, consequence} = resolve(state, effect)
      consequence
    end
  end

  defp block_after_damage(state, %{hp_lost: lost, after: %{hp: hp}} = damage)
       when lost > 0 and hp > 0 do
    {responses, state} =
      state
      |> Spire.Power.damage_block_responses(damage.target)
      |> Enum.map_reduce(state, fn {power, stacks, block}, state ->
        consume =
          Spire.PowerChange.new(
            :remove_power,
            damage.target,
            power,
            Quantity.literal(:count, stacks)
          )

        {state, consumed} = Spire.PowerChange.resolve(state, consume)
        {state, gained} = apply_effect(state, Effect.gain_block(damage.target, block))
        {%{consumed: consumed, block: gained}, state}
      end)

    {state, if(responses == [], do: damage, else: Map.put(damage, :damage_responses, responses))}
  end

  defp block_after_damage(state, damage), do: {state, damage}

  defp lose_hp(state, target, before, amount) do
    floor = Spire.Power.hp_floor(state, target)
    allowed = min(amount, max(0, before.hp - floor))
    {after_actor, lost} = Actor.lose_hp(before, allowed)
    {state, prevention} = HpLossGuard.prevent(state, target, lost)

    cond do
      prevention ->
        {state, before, 0, prevention}

      before.role == :player and lost > 0 and after_actor.hp == 0 ->
        case Spire.PowerChange.revive(state, target) do
          {next, nil} ->
            {next, after_actor, lost, nil}

          {next, revival} ->
            {next, %{after_actor | hp: revival.restored_hp}, lost, {:revived, revival}}
        end

      before.role == :enemy and lost > 0 and after_actor.hp == 0 ->
        {next, actor, recovery} = Spire.EnemyRecovery.attempt(state, target, after_actor)
        {next, actor, lost, recovery && {:recovered, recovery}}

      true ->
        prevention = if floor > 0 and allowed < min(amount, before.hp), do: %{hp_floor: floor}
        {state, after_actor, lost, prevention}
    end
  end

  defp add_hp_loss_response(consequence, nil), do: consequence

  defp add_hp_loss_response(consequence, {:revived, revival}),
    do: Map.put(consequence, :lethal_revival, revival)

  defp add_hp_loss_response(consequence, {:recovered, recovery}),
    do: Map.put(consequence, :enemy_recovery, recovery)

  defp add_hp_loss_response(consequence, prevention),
    do: Map.put(consequence, :hp_loss_prevention, prevention)
end
