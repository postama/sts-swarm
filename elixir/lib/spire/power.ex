defmodule Spire.Power do
  @moduledoc "Immutable stacked triggered abilities; identity groups applications, never dispatches rules."
  alias Spire.{
    AttackRetaliation,
    CardPlayRule,
    Condition,
    HitBonus,
    OrbModifier,
    Program,
    PowerRestriction,
    Quantity,
    Target,
    Trigger
  }

  @enforce_keys [:key, :triggers]
  defstruct [
    :key,
    :triggers,
    :max_stacks,
    card_rules: [],
    card_bonuses: [],
    hit_bonuses: [],
    orb_modifiers: [],
    card_block_bonus: nil,
    active: nil,
    hp_loss_cap: nil,
    hp_floor: nil,
    incoming_hit_cap: nil,
    outgoing_damage_cap: nil,
    incoming_hit_bonus: nil,
    block_after_damage: nil,
    reset_retention: [],
    turn_bonuses: [],
    blocked_gains: [],
    skip_end_turn_discard: false,
    lethal_revival: nil,
    stacking: :add,
    trigger_resolution: :scaled,
    duration: :combat,
    expiry: nil,
    death_arrival: [],
    enemy_recovery: nil,
    regrowth: nil,
    escape_gold_cost: nil,
    attack_retaliation: nil,
    facing_role: nil,
    restriction: nil
  ]

  @type t :: %__MODULE__{
          stacking: :add | :replace,
          duration: :combat | :end_turn | :next_turn | :after_reset | :attack_end | :enemy_action,
          restriction: nil | PowerRestriction.t()
        }

  def new(key, triggers, options \\ []) when is_binary(key) and is_list(triggers) do
    max_stacks = Keyword.get(options, :max_stacks)
    hit_bonuses = Keyword.get(options, :hit_bonuses, [])
    orb_modifiers = Keyword.get(options, :orb_modifiers, [])

    unless is_list(orb_modifiers) and Enum.all?(orb_modifiers, &is_struct(&1, OrbModifier)),
      do: raise(ArgumentError, "Power Orb modifiers must be typed definitions")

    stacking = Keyword.get(options, :stacking, :add)
    trigger_resolution = Keyword.get(options, :trigger_resolution, :scaled)
    duration = Keyword.get(options, :duration, :combat)
    expiry = Keyword.get(options, :expiry)
    death_arrival = Keyword.get(options, :death_arrival, [])
    enemy_recovery = Keyword.get(options, :enemy_recovery)
    regrowth = Keyword.get(options, :regrowth)
    escape_gold_cost = Keyword.get(options, :escape_gold_cost)
    attack_retaliation = Keyword.get(options, :attack_retaliation)
    facing_role = Keyword.get(options, :facing_role)
    restriction = Keyword.get(options, :restriction)
    card_rules = Keyword.get(options, :card_rules, [])
    card_bonuses = Keyword.get(options, :card_bonuses, [])

    unless is_list(card_bonuses) and Enum.all?(card_bonuses, &is_struct(&1, Spire.CardBonus)),
      do: raise(ArgumentError, "card bonuses must be typed filtered quantities")

    Enum.each(card_bonuses, fn bonus ->
      bonus.amount
      |> Quantity.bind_targets(%{self: "owner"})
      |> Quantity.bind_context(%{power_stacks: 1})
    end)

    card_block_bonus = Keyword.get(options, :card_block_bonus)
    active = Keyword.get(options, :active)
    hp_loss_cap = Keyword.get(options, :hp_loss_cap)
    hp_floor = Keyword.get(options, :hp_floor)
    incoming_hit_cap = Keyword.get(options, :incoming_hit_cap)
    outgoing_damage_cap = Keyword.get(options, :outgoing_damage_cap)
    incoming_hit_bonus = Keyword.get(options, :incoming_hit_bonus)
    block_after_damage = Keyword.get(options, :block_after_damage)

    unless is_nil(hp_loss_cap) or
             (is_struct(hp_loss_cap, Spire.HpLossCap) and duration == :next_turn),
           do: raise(ArgumentError, "HP-loss cap Powers must expire at the next turn")

    if hp_loss_cap do
      hp_loss_cap.limit
      |> Quantity.bind_targets(%{self: "owner"})
      |> Quantity.bind_context(%{power_stacks: 1})
    end

    if hp_floor do
      unless match?(%Quantity{unit: :hp}, hp_floor),
        do: raise(ArgumentError, "HP floor requires an HP quantity")

      _ = bind_amount(hp_floor, "owner", 1)
    end

    for amount <- [incoming_hit_cap, incoming_hit_bonus, outgoing_damage_cap],
        not is_nil(amount) do
      unless match?(%Quantity{unit: :damage}, amount),
        do: raise(ArgumentError, "damage modifiers require a damage quantity")

      _ = bind_amount(amount, "owner", 1)
    end

    if block_after_damage do
      unless match?(%Quantity{unit: :block}, block_after_damage),
        do: raise(ArgumentError, "damage response requires a Block quantity")

      _ = bind_amount(block_after_damage, "owner", 1)
    end

    reset_retention = Keyword.get(options, :reset_retention, [])
    turn_bonuses = Keyword.get(options, :turn_bonuses, [])
    blocked_gains = Keyword.get(options, :blocked_gains, [])

    unless is_list(turn_bonuses) and
             Enum.all?(
               turn_bonuses,
               &match?(%Quantity{unit: unit} when unit in [:energy, :count], &1)
             ) and
             is_list(blocked_gains) and Enum.uniq(blocked_gains) == blocked_gains and
             Enum.all?(blocked_gains, &(&1 in [:gold, :potions, :weak])),
           do: raise(ArgumentError, "invalid turn bonus or reward restriction")

    Enum.each(turn_bonuses, &bind_amount(&1, "owner", 1))
    skip_end_turn_discard = Keyword.get(options, :skip_end_turn_discard, false)
    lethal_revival = Keyword.get(options, :lethal_revival)

    unless is_list(reset_retention) and Enum.all?(reset_retention, &valid_retention?/1) and
             Enum.map(reset_retention, &retention_resource/1) ==
               Enum.sort(Enum.uniq(Enum.map(reset_retention, &retention_resource/1))),
           do: raise(ArgumentError, "invalid turn-reset resource retention")

    unless is_boolean(skip_end_turn_discard),
      do: raise(ArgumentError, "invalid end-turn discard policy")

    unless is_nil(lethal_revival) or
             match?(%Quantity{unit: :hp, expression: {:literal, hp}} when hp > 0, lethal_revival),
           do: raise(ArgumentError, "lethal revival requires a positive HP amount")

    unless is_nil(active) or
             (is_struct(active, Trigger) and
                ((active.event == :turn_end and not is_nil(active.max_per_turn)) or
                   (active.event == :activate_item and
                      (not is_nil(active.max_per_turn) or not is_nil(active.max_per_combat))))),
           do:
             raise(ArgumentError, "active abilities must have a supported event and usage limit")

    unless is_nil(card_block_bonus) or
             (is_struct(card_block_bonus, Quantity) and card_block_bonus.unit == :block),
           do: raise(ArgumentError, "card Block bonus must be a Block quantity")

    if card_block_bonus do
      card_block_bonus
      |> Quantity.bind_targets(%{self: "owner"})
      |> Quantity.bind_context(%{power_stacks: 1})
    end

    unless Enum.all?(
             Keyword.keys(options),
             &(&1 in [
                 :max_stacks,
                 :hit_bonuses,
                 :orb_modifiers,
                 :card_block_bonus,
                 :active,
                 :hp_loss_cap,
                 :hp_floor,
                 :incoming_hit_cap,
                 :outgoing_damage_cap,
                 :incoming_hit_bonus,
                 :block_after_damage,
                 :reset_retention,
                 :turn_bonuses,
                 :blocked_gains,
                 :skip_end_turn_discard,
                 :lethal_revival,
                 :stacking,
                 :trigger_resolution,
                 :duration,
                 :expiry,
                 :death_arrival,
                 :enemy_recovery,
                 :regrowth,
                 :escape_gold_cost,
                 :attack_retaliation,
                 :facing_role,
                 :restriction,
                 :card_rules,
                 :card_bonuses
               ])
           ) and
             (is_nil(max_stacks) or (is_integer(max_stacks) and max_stacks > 0)),
           do: raise(ArgumentError, "Power maximum stacks must be a positive integer or nil")

    unless is_list(hit_bonuses) and Enum.all?(hit_bonuses, &is_struct(&1, HitBonus)),
      do: raise(ArgumentError, "Power hit bonuses must be typed modifier definitions")

    unless stacking in [:add, :replace] and trigger_resolution in [:scaled, :per_stack] and
             duration in [
               :combat,
               :end_turn,
               :next_turn,
               :after_reset,
               :attack_end,
               :enemy_action
             ] and
             (is_nil(restriction) or is_struct(restriction, PowerRestriction)) and
             facing_role in [nil, :distinct_enemy_rows, :choose_player_row],
           do: raise(ArgumentError, "invalid Power policies")

    if expiry do
      unless duration == :enemy_action,
        do: raise(ArgumentError, "expiry body requires an enemy-action countdown")

      _ = Program.mechanics(expiry)
      _ = Program.bind_targets(expiry, %{self: "owner"})
    end

    unless is_list(death_arrival) and
             Enum.all?(
               death_arrival,
               &match?(%Spire.Summon{owner: {:binding, :self}, limit: nil}, &1)
             ),
           do:
             raise(
               ArgumentError,
               "a death arrival requires unbounded summons owned by the defeated enemy"
             )

    if not is_nil(enemy_recovery) and
         (not is_struct(enemy_recovery, Spire.EnemyRecovery) or death_arrival != []),
       do: raise(ArgumentError, "enemy recovery must be a typed alternative to a death arrival")

    unless is_nil(regrowth) or is_struct(regrowth, Spire.EnemyRegrowth),
      do: raise(ArgumentError, "enemy regrowth must be a typed rule")

    if not is_nil(escape_gold_cost) do
      unless match?(%Quantity{unit: :gold}, escape_gold_cost),
        do: raise(ArgumentError, "escape cost requires a Gold quantity")

      _ = bind_amount(escape_gold_cost, "owner", 1)
    end

    if attack_retaliation do
      unless match?(%AttackRetaliation{damage: %Quantity{unit: :damage}}, attack_retaliation),
        do: raise(ArgumentError, "Attack retaliation requires a damage quantity")

      _ = bind_amount(attack_retaliation.damage, "owner", 1)
    end

    unless is_list(card_rules) and Enum.all?(card_rules, &is_struct(&1, CardPlayRule)),
      do: raise(ArgumentError, "Power card rules must be typed")

    Enum.each(card_rules, &CardPlayRule.validate!/1)

    if restriction, do: PowerRestriction.validate!(restriction)

    Enum.each(hit_bonuses, fn bonus ->
      bindings = hit_bindings("owner", if(bonus.binding == :target, do: "target"))

      bonus
      |> HitBonus.bind_targets(bindings)
      |> HitBonus.bind_context(%{power_stacks: 1})
    end)

    Enum.each(triggers ++ if(active, do: [active], else: []), fn
      %Trigger{card: nil} = trigger ->
        unless trigger.actor in [nil, Target.relative(:self)],
          do: raise(ArgumentError, "Power event actor must be its owner or unfiltered")

        _ =
          bind(trigger, "owner", 1, %{
            row_player: "player",
            all_players: "player",
            source_player: "player"
          })

      _ ->
        raise ArgumentError, "expected an owner-scoped Power trigger"
    end)

    %__MODULE__{
      key: key,
      triggers: triggers,
      max_stacks: max_stacks,
      hit_bonuses: hit_bonuses,
      orb_modifiers: orb_modifiers,
      card_block_bonus: card_block_bonus,
      active: active,
      hp_loss_cap: hp_loss_cap,
      hp_floor: hp_floor,
      incoming_hit_cap: incoming_hit_cap,
      outgoing_damage_cap: outgoing_damage_cap,
      incoming_hit_bonus: incoming_hit_bonus,
      block_after_damage: block_after_damage,
      reset_retention: Enum.map(reset_retention, &canonical_retention/1),
      turn_bonuses: turn_bonuses,
      blocked_gains: Enum.sort(blocked_gains),
      skip_end_turn_discard: skip_end_turn_discard,
      lethal_revival: lethal_revival,
      card_rules: card_rules,
      card_bonuses: card_bonuses,
      stacking: stacking,
      trigger_resolution: trigger_resolution,
      duration: duration,
      expiry: expiry,
      death_arrival: death_arrival,
      enemy_recovery: enemy_recovery,
      regrowth: regrowth,
      escape_gold_cost: escape_gold_cost,
      attack_retaliation: attack_retaliation,
      facing_role: facing_role,
      restriction: restriction
    }
  end

  def bind(trigger, owner, stacks, bindings \\ %{}) do
    trigger = Trigger.bind_targets(trigger, Map.put(bindings, :self, owner))
    context = %{power_stacks: stacks}

    %{
      trigger
      | body: Program.bind_context(trigger.body, context),
        condition: Condition.bind_context(trigger.condition, context),
        resolution_condition: Condition.bind_context(trigger.resolution_condition, context)
    }
  end

  def mechanics(%__MODULE__{} = power) do
    %{
      triggers: Enum.map(power.triggers, &Trigger.mechanics/1),
      active: if(power.active, do: Trigger.mechanics(power.active), else: nil),
      hp_loss_cap:
        if(power.hp_loss_cap, do: Spire.HpLossCap.mechanics(power.hp_loss_cap), else: nil),
      turn_bonuses: Enum.map(power.turn_bonuses, &Quantity.mechanics/1),
      blocked_gains: power.blocked_gains,
      reset_retention:
        Enum.map(power.reset_retention, fn resource ->
          %{
            at: :turn_reset,
            resource: retention_resource(resource),
            amount: Quantity.mechanics(retention_amount(resource))
          }
        end),
      card_rules: Enum.map(power.card_rules, &CardPlayRule.mechanics/1),
      card_bonuses: Enum.map(power.card_bonuses, &Spire.CardBonus.mechanics/1),
      hit_bonuses: Enum.map(power.hit_bonuses, &HitBonus.mechanics/1),
      orb_modifiers: Enum.map(power.orb_modifiers, &OrbModifier.mechanics/1),
      card_block_bonus:
        if(power.card_block_bonus, do: Quantity.mechanics(power.card_block_bonus), else: nil),
      stacking: power.stacking,
      trigger_resolution: power.trigger_resolution,
      duration: power.duration,
      restriction:
        if(power.restriction, do: PowerRestriction.mechanics(power.restriction), else: nil),
      max_stacks:
        if(is_nil(power.max_stacks),
          do: nil,
          else: Quantity.mechanics(Quantity.literal(:count, power.max_stacks))
        )
    }
    |> put_if(:skip_end_turn_discard, power.skip_end_turn_discard, power.skip_end_turn_discard)
    |> put_if(:hp_floor, power.hp_floor, power.hp_floor && Quantity.mechanics(power.hp_floor))
    |> put_if(
      :enemy_recovery,
      power.enemy_recovery,
      power.enemy_recovery && Spire.EnemyRecovery.mechanics(power.enemy_recovery)
    )
    |> put_if(
      :regrowth,
      power.regrowth,
      power.regrowth && Spire.EnemyRegrowth.mechanics(power.regrowth)
    )
    |> put_if(
      :escape_gold_cost,
      power.escape_gold_cost,
      power.escape_gold_cost && Quantity.mechanics(power.escape_gold_cost)
    )
    |> put_if(
      :attack_retaliation,
      power.attack_retaliation,
      power.attack_retaliation && AttackRetaliation.mechanics(power.attack_retaliation)
    )
    |> put_if(:facing_role, power.facing_role, power.facing_role)
    |> put_if(:expiry, power.expiry, power.expiry && Program.mechanics(power.expiry))
    |> put_if(
      :death_arrival,
      power.death_arrival != [],
      Enum.map(power.death_arrival, &Program.mechanics/1)
    )
    |> put_if(
      :incoming_hit_cap,
      power.incoming_hit_cap,
      power.incoming_hit_cap && Quantity.mechanics(power.incoming_hit_cap)
    )
    |> put_if(
      :outgoing_damage_cap,
      power.outgoing_damage_cap,
      power.outgoing_damage_cap && Quantity.mechanics(power.outgoing_damage_cap)
    )
    |> put_if(
      :incoming_hit_bonus,
      power.incoming_hit_bonus,
      power.incoming_hit_bonus && Quantity.mechanics(power.incoming_hit_bonus)
    )
    |> put_if(
      :block_after_damage,
      power.block_after_damage,
      power.block_after_damage && Quantity.mechanics(power.block_after_damage)
    )
    |> put_if(
      :lethal_revival,
      power.lethal_revival,
      power.lethal_revival && Quantity.mechanics(power.lethal_revival)
    )
  end

  defp put_if(map, _key, condition, _value) when condition in [nil, false], do: map
  defp put_if(map, key, _condition, value), do: Map.put(map, key, value)

  @doc "Limits an already modified hit before it consumes Block."
  def limit_hit(state, target, amount) do
    for {_key, entry} <- Spire.PowerChange.sources(state, target),
        entry.stacks > 0,
        cap = entry.definition.incoming_hit_cap,
        cap,
        reduce: amount do
      damage -> min(damage, Quantity.evaluate(bind_amount(cap, target, entry.stacks), state))
    end
  end

  @doc "Limits damage dealt by the identified source after damage modifiers and before Block."
  def limit_outgoing_damage(state, source, amount) do
    _ = Spire.State.actor!(state, source)

    for {_key, entry} <- Spire.PowerChange.sources(state, source),
        entry.stacks > 0,
        cap = entry.definition.outgoing_damage_cap,
        cap,
        reduce: amount do
      damage -> min(damage, Quantity.evaluate(bind_amount(cap, source, entry.stacks), state))
    end
  end

  @doc "Adds the target-side bonuses before applying Weak and Vulnerable."
  def incoming_hit_bonus(state, target) do
    for {_key, entry} <- Spire.PowerChange.sources(state, target),
        entry.stacks > 0,
        bonus = entry.definition.incoming_hit_bonus,
        bonus,
        reduce: 0 do
      extra -> extra + Quantity.evaluate(bind_amount(bonus, target, entry.stacks), state)
    end
  end

  @doc "Returns each one-use Block response and its typed amount after a surviving damage event."
  def damage_block_responses(state, owner) do
    for {_, entry} <- Spire.PowerChange.sources(state, owner),
        entry.stacks > 0,
        amount = entry.definition.block_after_damage,
        amount,
        do: {entry.definition, entry.stacks, bind_amount(amount, owner, entry.stacks)}
  end

  defp valid_retention?(resource) when resource in [:block, :energy], do: true

  defp valid_retention?(%Quantity{unit: unit} = amount) when unit in [:block, :energy] do
    _ = bind_amount(amount, "owner", 1)
    true
  end

  defp valid_retention?(_), do: false

  defp canonical_retention(%Quantity{unit: resource} = amount) do
    if amount == retention_amount(resource), do: resource, else: amount
  end

  defp canonical_retention(resource), do: resource

  defp retention_resource(%Quantity{unit: resource}), do: resource
  defp retention_resource(resource), do: resource

  defp retention_amount(%Quantity{} = amount), do: amount
  defp retention_amount(resource), do: Quantity.resource(Target.relative(:self), resource)

  defp bind_amount(amount, owner, stacks) do
    amount
    |> Quantity.bind_targets(%{self: owner})
    |> Quantity.bind_context(%{power_stacks: stacks})
  end

  @doc "Stable installation slots shared by automatic and manually activated abilities."
  def ability_entries(power, stacks) do
    ordinary =
      power.triggers
      |> Enum.with_index()
      |> Enum.flat_map(fn {trigger, index} ->
        case power.trigger_resolution do
          :scaled -> [{Integer.to_string(index), trigger, stacks}]
          :per_stack -> for n <- 1..stacks, do: {"#{index}/#{n}", trigger, 1}
        end
      end)

    ordinary ++ if(power.active, do: [{"active", power.active, stacks}], else: [])
  end

  @doc "Evaluates full or partial retention against the live resource; use the strongest active rule."
  def retained_on_reset(state, owner, resource) when resource in [:block, :energy] do
    current = Map.fetch!(Spire.State.actor!(state, owner), resource)

    for {_key, entry} <- Spire.PowerChange.sources(state, owner),
        entry.stacks > 0,
        rule <- entry.definition.reset_retention,
        retention_resource(rule) == resource,
        reduce: 0 do
      retained ->
        amount = rule |> retention_amount() |> bind_amount(owner, entry.stacks)
        max(retained, min(current, Quantity.evaluate(amount, state)))
    end
  end

  def retains_on_reset?(state, owner, resource) when resource in [:block, :energy] do
    Enum.any?(Spire.PowerChange.sources(state, owner), fn {_key, entry} ->
      entry.stacks > 0 and
        Enum.any?(
          entry.definition.reset_retention,
          &(retention_resource(&1) == resource)
        )
    end)
  end

  def turn_bonus(state, owner, unit) when unit in [:energy, :count] do
    for {_key, entry} <- Spire.PowerChange.sources(state, owner),
        entry.stacks > 0,
        %Quantity{unit: ^unit} = bonus <- entry.definition.turn_bonuses,
        reduce: 0 do
      total -> total + Quantity.evaluate(bind_amount(bonus, owner, entry.stacks), state)
    end
  end

  def blocks_gain?(state, owner, resource) when resource in [:gold, :potions, :weak] do
    Enum.any?(Spire.PowerChange.sources(state, owner), fn {_key, entry} ->
      entry.stacks > 0 and resource in entry.definition.blocked_gains
    end)
  end

  @doc "The strongest active HP floor across this actor's Powers."
  def hp_floor(state, owner) do
    for {_, entry} <- Spire.PowerChange.sources(state, owner),
        entry.stacks > 0,
        quantity = entry.definition.hp_floor,
        quantity,
        reduce: 0 do
      floor -> max(floor, Quantity.evaluate(bind_amount(quantity, owner, entry.stacks), state))
    end
  end

  def escape_gold_cost(state, owner) do
    for {_, entry} <- Spire.PowerChange.sources(state, owner),
        entry.stacks > 0,
        quantity = entry.definition.escape_gold_cost,
        quantity,
        reduce: 0 do
      gold -> gold + Quantity.evaluate(bind_amount(quantity, owner, entry.stacks), state)
    end
  end

  def attack_retaliation(state, owner) do
    for {_, entry} <- Spire.PowerChange.sources(state, owner),
        retaliation = entry.definition.attack_retaliation,
        entry.stacks > 0,
        reduce: 0 do
      total ->
        total + Quantity.evaluate(bind_amount(retaliation.damage, owner, entry.stacks), state)
    end
  end

  def facing_role?(state, owner, role) do
    Enum.any?(Spire.PowerChange.sources(state, owner), fn {_, entry} ->
      entry.stacks > 0 and entry.definition.facing_role == role
    end)
  end

  def skips_end_turn_discard?(state, owner) do
    Enum.any?(Spire.PowerChange.sources(state, owner), fn {_key, entry} ->
      entry.stacks > 0 and entry.definition.skip_end_turn_discard
    end)
  end

  def card_play_blocked?(state, owner) do
    Enum.any?(Spire.PowerChange.sources(state, owner), fn {_key, entry} ->
      PowerRestriction.blocked?(entry.definition.restriction, entry.stacks)
    end)
  end

  @doc "Evaluates live stacked card Block modifiers without content-key dispatch."
  def card_block_bonus(state, owner) do
    Spire.PowerChange.sources(state, owner)
    |> Enum.reduce(0, fn {_key, entry}, total ->
      if entry.stacks > 0 and entry.definition.card_block_bonus do
        amount =
          bind_amount(entry.definition.card_block_bonus, owner, entry.stacks)

        total + Quantity.evaluate(amount, state)
      else
        total
      end
    end)
  end

  @doc "Live card-specific bonuses; typed Block totals also include unfiltered card Block bonuses."
  def card_bonus(state, owner, traits, unit, fixed_zero \\ false) do
    base = if unit == :block, do: card_block_bonus(state, owner), else: 0

    Spire.PowerChange.sources(state, owner)
    |> Enum.reduce(base, fn {_key, entry}, total ->
      Enum.reduce(entry.definition.card_bonuses, total, fn bonus, subtotal ->
        if entry.stacks > 0 and bonus.amount.unit == unit and
             (bonus.cost_requirement == :any or fixed_zero) and
             Spire.CardFilter.evaluate(bonus.filter, traits) do
          amount = bind_amount(bonus.amount, owner, entry.stacks)

          subtotal + Quantity.evaluate(amount, state)
        else
          subtotal
        end
      end)
    end)
  end

  @doc "Captures all live owner-bound passive bonuses without changing state or consulting content IDs."
  def hit_bonus(state, owner, kind \\ :ordinary, target \\ nil)
      when kind in [:ordinary, :shiv_token] do
    binding = if is_nil(target), do: :owner, else: :target
    targets = hit_bindings(owner, target)

    Spire.PowerChange.sources(state, owner)
    |> Enum.filter(fn {_key, entry} -> entry.stacks > 0 end)
    |> Enum.reduce(0, fn {_key, entry}, sum ->
      entry.definition.hit_bonuses
      |> Enum.filter(&(&1.binding == binding and &1.applies_to in [:all_hits, kind]))
      |> Enum.reduce(sum, fn bonus, current ->
        bound =
          bonus
          |> HitBonus.bind_targets(targets)
          |> HitBonus.bind_context(%{power_stacks: entry.stacks})

        current + HitBonus.evaluate(bound, state)
      end)
    end)
  end

  defp hit_bindings(owner, nil), do: %{self: owner}
  defp hit_bindings(owner, target), do: %{self: owner, target: target}
end
