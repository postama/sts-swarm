defmodule Spire.PowerChange do
  @moduledoc "Compositional application/removal of a structured Power with exact stack state."
  alias Spire.{Power, PowerRestriction, Quantity, State, Target}
  @enforce_keys [:op, :owner, :power, :amount]
  defstruct [:op, :owner, :power, :amount]
  @type t :: %__MODULE__{}

  def new(op, owner, %Power{} = power, %Quantity{unit: :count} = amount)
      when op in [:apply_power, :remove_power] do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid Power owner")
    %__MODULE__{op: op, owner: owner, power: power, amount: amount}
  end

  def bind_targets(change, bindings),
    do: %{
      change
      | owner: Target.bind(change.owner, bindings),
        amount: Quantity.bind_targets(change.amount, bindings)
    }

  def mechanics(change),
    do: %{
      op: change.op,
      owner: Target.mechanics(change.owner),
      power: Power.mechanics(change.power),
      amount: Quantity.mechanics(change.amount)
    }

  @doc "Live sources share the same stack, modifier and trigger evaluation."
  def sources(state, owner), do: state.powers |> Map.get(owner, %{}) |> Enum.sort()

  @doc "Retires a defeated enemy's installed effects after capturing its death window."
  def retire_defeated(state, %{target: owner, defeated: true, before: %{role: :enemy}}),
    do: retire_owner(state, owner)

  def retire_defeated(state, _result), do: state

  def retire_owner(state, owner) do
    Enum.reduce(sources(state, owner), state, fn {_, entry}, current ->
      power = entry.definition
      put_instance(current, owner, power, 0, false)
    end)
  end

  @doc "Projects one combat item instance into the shared ability path without playing a Power card."
  def install_item(state, owner, kind, instance, %Power{} = abilities)
      when kind in [:relic, :potion] and is_binary(instance) do
    key = item_key(kind, instance)
    power = %{abilities | key: key}

    if Enum.any?(sources(state, owner), fn {id, _entry} -> id == key end),
      do: raise(ArgumentError, "combat item already installed")

    resolve(state, new(:apply_power, owner, power, Quantity.literal(:count, 1)))
  end

  def item_key(kind, instance) when kind in [:relic, :potion] and is_binary(instance),
    do: "@" <> Atom.to_string(kind) <> "/" <> Base.url_encode64(instance, padding: false)

  def source_kind("@relic/" <> _), do: :relic
  def source_kind("@potion/" <> _), do: :potion
  def source_kind(_), do: :power

  @doc "Consumes a lethal revival only after all earlier HP-loss rules have allowed lethal loss."
  def revive(state, owner) do
    case Enum.find(sources(state, owner), fn {_key, entry} ->
           entry.stacks > 0 and not is_nil(entry.definition.lethal_revival)
         end) do
      nil ->
        Spire.PotionInventory.revive(state, owner)

      {key, entry} ->
        {next, _} =
          resolve(state, new(:remove_power, owner, entry.definition, Quantity.literal(:count, 1)))

        hp = Quantity.evaluate(entry.definition.lethal_revival, state)
        {next, %{source: key, restored_hp: min(hp, State.actor!(state, owner).max_hp)}}
    end
  end

  def resolve(%State{} = state, %__MODULE__{} = change) do
    actor = State.actor!(state, change.owner)

    if actor.role != :enemy and
         (change.power.duration == :enemy_action or change.power.death_arrival != [] or
            not is_nil(change.power.enemy_recovery) or not is_nil(change.power.regrowth)),
       do: raise(ArgumentError, "enemy-action countdowns and recovery require an enemy owner")

    powers = Map.get(state.powers, change.owner, %{})
    current = Map.get(powers, change.power.key)

    if current && current.definition != change.power,
      do: raise(ArgumentError, "Power key already has a different definition")

    before = if current, do: current.stacks, else: 0
    amount = Quantity.evaluate(change.amount, state)

    after_count =
      cond do
        change.op == :remove_power -> max(0, before - amount)
        change.power.stacking == :replace and amount > 0 -> amount
        true -> before + amount
      end

    after_count =
      if change.op == :apply_power and not is_nil(change.power.max_stacks),
        do: min(change.power.max_stacks, after_count),
        else: after_count

    present =
      after_count > 0 or
        (change.op == :apply_power and not is_nil(current) and
           PowerRestriction.budget?(change.power.restriction))

    state = put_instance(state, change.owner, change.power, after_count, present)
    cap_before = State.actor!(state, change.owner).hp_loss_cap_remaining

    state =
      if change.power.hp_loss_cap do
        cond do
          change.op == :apply_power and after_count > 0 ->
            Spire.HpLossCap.apply(state, change.owner, change.power.hp_loss_cap, after_count)

          change.op == :remove_power and
              not Enum.any?(Map.get(state.powers, change.owner, %{}), fn {_, entry} ->
                entry.definition.hp_loss_cap != nil
              end) ->
            actor = State.actor!(state, change.owner)
            State.put_actor(state, change.owner, %{actor | hp_loss_cap_remaining: nil})

          true ->
            state
        end
      else
        state
      end

    {state,
     %{
       op: change.op,
       owner: change.owner,
       power: Power.mechanics(change.power),
       amount: amount,
       before_stacks: before,
       after_stacks: after_count,
       stack_change: after_count - before,
       hp_loss_cap_before: cap_before,
       hp_loss_cap_after: State.actor!(state, change.owner).hp_loss_cap_remaining
     }}
  end

  @doc "Consumes each matching one-use source once, including free autoplay and already-zero-cost cards."
  def consume_card_rules(state, owner, card) do
    Spire.CardPlayRule.matching(state, owner, card)
    |> Enum.filter(fn {_, _, rule} -> rule.copies == 0 end)
    |> Enum.group_by(fn {key, _, _} -> key end)
    |> Enum.sort()
    |> Enum.reduce({state, []}, fn {_key, matches}, {current, trace} ->
      {_, entry, _} = hd(matches)

      count =
        matches
        |> Enum.map(fn {_, entry, rule} -> Spire.CardPlayRule.consumption(rule, entry) end)
        |> Enum.max()

      if count == 0 do
        {current, trace}
      else
        {next, result} =
          resolve(
            current,
            new(:remove_power, owner, entry.definition, Quantity.literal(:count, count))
          )

        {next, trace ++ [Map.put(result, :op, :card_rule_consumed)]}
      end
    end)
  end

  @doc "Reserves one eligible multiplication source; larger multipliers take precedence as in Python."
  def consume_replay(state, owner, card) do
    matches =
      if Spire.CardFilter.evaluate(Spire.CardFilter.replay_eligible(), card) do
        Spire.CardPlayRule.matching(state, owner, card)
        |> Enum.filter(fn {_, _, rule} -> rule.copies > 0 end)
        |> Enum.sort_by(fn {key, _, rule} -> {-rule.copies, key} end)
      else
        []
      end

    case matches do
      [] ->
        {state, 0, []}

      [{_, entry, rule} | _] ->
        {next, result} =
          resolve(state, new(:remove_power, owner, entry.definition, Quantity.literal(:count, 1)))

        {next, rule.copies, [Map.put(result, :op, :replay_grant_reserved)]}
    end
  end

  @doc "Spends each active owner budget according to its restriction at card start; zero remains an active gate."
  def consume_card_play(state, owner, card) do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.sort()
    |> Enum.filter(fn {_key, entry} ->
      PowerRestriction.budget?(entry.definition.restriction) and
        entry.stacks >= entry.definition.restriction.spend and
        not PowerRestriction.exempt?(entry.definition.restriction, card)
    end)
    |> Enum.reduce({state, []}, fn {_key, entry}, {state, trace} ->
      spend = entry.definition.restriction.spend
      after_count = entry.stacks - spend
      state = put_instance(state, owner, entry.definition, after_count, true)

      result = %{
        op: :card_play_budget_spent,
        owner: owner,
        power: Power.mechanics(entry.definition),
        amount: spend,
        before_stacks: entry.stacks,
        after_stacks: after_count
      }

      {state, trace ++ [result]}
    end)
  end

  defp put_instance(state, owner, power, stacks, present) do
    powers = Map.get(state.powers, owner, %{})

    powers =
      if present,
        do: Map.put(powers, power.key, %{definition: power, stacks: stacks}),
        else: Map.delete(powers, power.key)

    owners =
      if map_size(powers) == 0,
        do: Map.delete(state.powers, owner),
        else: Map.put(state.powers, owner, powers)

    prefix = prefix(owner, power.key)

    triggers =
      state.reactions.triggers
      |> Enum.reject(fn {id, _} -> String.starts_with?(id, prefix) end)
      |> Map.new()

    triggers =
      if not present or stacks == 0,
        do: triggers,
        else:
          Power.ability_entries(power, stacks)
          |> Enum.reduce(triggers, fn {slot, trigger, captured_stacks}, acc ->
            Map.put(acc, prefix <> slot, bind_trigger(state, trigger, owner, captured_stacks))
          end)

    %{state | powers: owners, reactions: %{state.reactions | triggers: triggers}}
  end

  defp bind_trigger(state, trigger, owner, stacks) do
    bindings =
      case {State.actor!(state, owner).role,
            for({id, actor} <- state.actors, actor.role == :player, do: id)} do
        {:enemy, [player]} -> %{row_player: player, all_players: player}
        _ -> %{}
      end

    Power.bind(trigger, owner, stacks, bindings)
  end

  def expiring_after_end_turn?(state, owner),
    do:
      Enum.any?(Map.get(state.powers, owner, %{}), fn {_key, entry} ->
        entry.definition.duration == :end_turn
      end)

  @doc "Expires owner-bound Powers after end-turn abilities, before discard and enemy actions."
  def expire_after_end_turn(state, owner) do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.sort()
    |> Enum.filter(fn {_key, entry} -> entry.definition.duration == :end_turn end)
    |> Enum.reduce({state, []}, fn {_key, entry}, {state, trace} ->
      {next, result} =
        resolve(
          state,
          new(:remove_power, owner, entry.definition, Quantity.literal(:count, entry.stacks))
        )

      {next, trace ++ [Map.put(result, :reason, :end_turn_expiry)]}
    end)
  end

  def active_id(owner, key), do: prefix(owner, key) <> "active"

  def expire_before_turn_start(state, owner),
    do: expire_matching(state, owner, :next_turn, :next_turn_expiry)

  def expire_after_turn_reset(state, owner),
    do: expire_matching(state, owner, :after_reset, :after_reset_expiry)

  def expire_after_attack(state, owner),
    do: expire_matching(state, owner, :attack_end, :attack_end_expiry)

  @doc "Consumes one use of each enemy-action countdown and builds the completed expiry bodies."
  def tick_enemy_action(state, owner) do
    for {_, entry} <- sources(state, owner),
        entry.definition.duration == :enemy_action,
        reduce: {state, [], []} do
      {current, trace, bodies} ->
        power = entry.definition

        {next, result} =
          resolve(current, new(:remove_power, owner, power, Quantity.literal(:count, 1)))

        bodies =
          if entry.stacks == 1 and power.expiry,
            do: [Spire.Program.bind_targets(power.expiry, %{self: owner}) | bodies],
            else: bodies

        {next, trace ++ [Map.put(result, :reason, :enemy_action_countdown)], bodies}
    end
  end

  defp expire_matching(state, owner, duration, reason) do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.sort()
    |> Enum.filter(fn {_, entry} -> entry.definition.duration == duration end)
    |> Enum.reduce({state, []}, fn {_, entry}, {current, trace} ->
      {next, result} =
        resolve(
          current,
          new(:remove_power, owner, entry.definition, Quantity.literal(:count, entry.stacks))
        )

      {next, trace ++ [Map.put(result, :reason, reason)]}
    end)
  end

  defp prefix(owner, key),
    do:
      "@power/" <>
        Base.url_encode64(owner, padding: false) <>
        "/" <>
        Base.url_encode64(key, padding: false) <> "/"

  def validate_state!(%State{} = state) do
    Enum.each(state.powers, fn {owner, powers} ->
      _ = State.actor!(state, owner)

      Enum.each(powers, fn {key, entry} ->
        _ =
          Power.new(entry.definition.key, entry.definition.triggers,
            max_stacks: entry.definition.max_stacks,
            hit_bonuses: entry.definition.hit_bonuses,
            orb_modifiers: entry.definition.orb_modifiers,
            card_block_bonus: entry.definition.card_block_bonus,
            card_bonuses: entry.definition.card_bonuses,
            card_rules: entry.definition.card_rules,
            active: entry.definition.active,
            hp_loss_cap: entry.definition.hp_loss_cap,
            hp_floor: entry.definition.hp_floor,
            incoming_hit_cap: entry.definition.incoming_hit_cap,
            incoming_hit_bonus: entry.definition.incoming_hit_bonus,
            block_after_damage: entry.definition.block_after_damage,
            reset_retention: entry.definition.reset_retention,
            turn_bonuses: entry.definition.turn_bonuses,
            blocked_gains: entry.definition.blocked_gains,
            skip_end_turn_discard: entry.definition.skip_end_turn_discard,
            lethal_revival: entry.definition.lethal_revival,
            stacking: entry.definition.stacking,
            trigger_resolution: entry.definition.trigger_resolution,
            duration: entry.definition.duration,
            expiry: entry.definition.expiry,
            death_arrival: entry.definition.death_arrival,
            enemy_recovery: entry.definition.enemy_recovery,
            regrowth: entry.definition.regrowth,
            escape_gold_cost: entry.definition.escape_gold_cost,
            restriction: entry.definition.restriction
          )

        unless entry.definition.key == key and is_integer(entry.stacks) and entry.stacks >= 0 and
                 (entry.stacks > 0 or PowerRestriction.budget?(entry.definition.restriction)) and
                 (is_nil(entry.definition.max_stacks) or
                    entry.stacks <= entry.definition.max_stacks),
               do: raise(ArgumentError, "invalid Power instance")
      end)
    end)

    expected =
      for {owner, powers} <- state.powers,
          {key, entry} <- powers,
          entry.stacks > 0,
          {slot, trigger, captured_stacks} <-
            Power.ability_entries(entry.definition, entry.stacks),
          into: %{},
          do: {prefix(owner, key) <> slot, bind_trigger(state, trigger, owner, captured_stacks)}

    actual =
      state.reactions.triggers
      |> Enum.filter(fn {id, _} -> String.starts_with?(id, "@power/") end)
      |> Map.new()

    unless actual == expected,
      do: raise(ArgumentError, "Power stacks and installed abilities disagree")

    state
  end
end
