defmodule Spire.Power do
  @moduledoc "Immutable stacked triggered abilities; identity groups applications, never dispatches rules."
  alias Spire.{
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
    reset_retention: [],
    stacking: :add,
    trigger_resolution: :scaled,
    duration: :combat,
    restriction: nil
  ]

  @type t :: %__MODULE__{
          stacking: :add | :replace,
          duration: :combat | :end_turn | :next_turn,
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

    unless is_nil(hp_loss_cap) or
             (is_struct(hp_loss_cap, Spire.HpLossCap) and duration == :next_turn),
           do: raise(ArgumentError, "HP-loss cap Powers must expire at the next turn")

    if hp_loss_cap do
      hp_loss_cap.limit
      |> Quantity.bind_targets(%{self: "owner"})
      |> Quantity.bind_context(%{power_stacks: 1})
    end

    reset_retention = Keyword.get(options, :reset_retention, [])

    unless is_list(reset_retention) and reset_retention == Enum.sort(Enum.uniq(reset_retention)) and
             Enum.all?(reset_retention, &(&1 in [:block])),
           do: raise(ArgumentError, "invalid turn-reset resource retention")

    unless is_nil(active) or
             (is_struct(active, Trigger) and active.event == :turn_end and
                is_integer(active.max_per_turn) and active.max_per_turn > 0),
           do: raise(ArgumentError, "active Power must have a bounded end-turn ability")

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
                 :reset_retention,
                 :stacking,
                 :trigger_resolution,
                 :duration,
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
             duration in [:combat, :end_turn, :next_turn] and
             (is_nil(restriction) or is_struct(restriction, PowerRestriction)),
           do: raise(ArgumentError, "invalid Power policies")

    unless is_list(card_rules) and Enum.all?(card_rules, &is_struct(&1, CardPlayRule)),
      do: raise(ArgumentError, "Power card rules must be typed")

    Enum.each(card_rules, &CardPlayRule.validate!/1)

    if restriction, do: PowerRestriction.validate!(restriction)

    Enum.each(hit_bonuses, fn bonus ->
      bonus
      |> HitBonus.bind_targets(%{self: "owner"})
      |> HitBonus.bind_context(%{power_stacks: 1})
    end)

    Enum.each(triggers ++ if(active, do: [active], else: []), fn
      %Trigger{card: nil} = trigger ->
        unless trigger.actor in [nil, Target.relative(:self)],
          do: raise(ArgumentError, "Power event actor must be its owner or unfiltered")

        _ = bind(trigger, "owner", 1)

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
      reset_retention: reset_retention,
      card_rules: card_rules,
      card_bonuses: card_bonuses,
      stacking: stacking,
      trigger_resolution: trigger_resolution,
      duration: duration,
      restriction: restriction
    }
  end

  def bind(trigger, owner, stacks) do
    trigger = Trigger.bind_targets(trigger, %{self: owner})
    context = %{power_stacks: stacks}

    %{
      trigger
      | body: Program.bind_context(trigger.body, context),
        condition: Condition.bind_context(trigger.condition, context),
        resolution_condition: Condition.bind_context(trigger.resolution_condition, context)
    }
  end

  def mechanics(%__MODULE__{} = power),
    do: %{
      triggers: Enum.map(power.triggers, &Trigger.mechanics/1),
      active: if(power.active, do: Trigger.mechanics(power.active), else: nil),
      hp_loss_cap:
        if(power.hp_loss_cap, do: Spire.HpLossCap.mechanics(power.hp_loss_cap), else: nil),
      reset_retention:
        Enum.map(power.reset_retention, fn resource ->
          %{
            at: :turn_reset,
            resource: resource,
            amount: Quantity.mechanics(Quantity.resource(Target.relative(:self), resource))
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

  def retains_on_reset?(state, owner, resource) when resource in [:block] do
    state.powers
    |> Map.get(owner, %{})
    |> Map.values()
    |> Enum.any?(&(&1.stacks > 0 and resource in &1.definition.reset_retention))
  end

  def card_play_blocked?(state, owner),
    do:
      state.powers
      |> Map.get(owner, %{})
      |> Map.values()
      |> Enum.any?(&PowerRestriction.blocked?(&1.definition.restriction, &1.stacks))

  @doc "Evaluates live stacked card Block modifiers without content-key dispatch."
  def card_block_bonus(state, owner) do
    state.powers
    |> Map.get(owner, %{})
    |> Map.values()
    |> Enum.reduce(0, fn entry, total ->
      if entry.stacks > 0 and entry.definition.card_block_bonus do
        amount =
          entry.definition.card_block_bonus
          |> Quantity.bind_targets(%{self: owner})
          |> Quantity.bind_context(%{power_stacks: entry.stacks})

        total + Quantity.evaluate(amount, state)
      else
        total
      end
    end)
  end

  @doc "Live card-specific bonuses; typed Block totals also include unfiltered card Block bonuses."
  def card_bonus(state, owner, traits, unit) do
    base = if unit == :block, do: card_block_bonus(state, owner), else: 0

    state.powers
    |> Map.get(owner, %{})
    |> Map.values()
    |> Enum.reduce(base, fn entry, total ->
      Enum.reduce(entry.definition.card_bonuses, total, fn bonus, subtotal ->
        if entry.stacks > 0 and bonus.amount.unit == unit and
             Spire.CardFilter.evaluate(bonus.filter, traits) do
          amount =
            bonus.amount
            |> Quantity.bind_targets(%{self: owner})
            |> Quantity.bind_context(%{power_stacks: entry.stacks})

          subtotal + Quantity.evaluate(amount, state)
        else
          subtotal
        end
      end)
    end)
  end

  @doc "Captures all live owner-bound passive bonuses without changing state or consulting content IDs."
  def hit_bonus(state, owner, kind \\ :ordinary) when kind in [:ordinary, :shiv_token] do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.filter(fn {_key, entry} -> entry.stacks > 0 end)
    |> Enum.reduce(0, fn {_key, entry}, sum ->
      entry.definition.hit_bonuses
      |> Enum.filter(
        &(&1.applies_to == :all_hits or
            (&1.applies_to == :shiv_token and kind == :shiv_token))
      )
      |> Enum.reduce(sum, fn bonus, current ->
        bound =
          bonus
          |> HitBonus.bind_targets(%{self: owner})
          |> HitBonus.bind_context(%{power_stacks: entry.stacks})

        current + HitBonus.evaluate(bound, state)
      end)
    end)
  end
end
