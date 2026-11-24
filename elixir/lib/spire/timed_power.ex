defmodule Spire.TimedPower do
  @moduledoc "Independent finite Power instances, composed from one-shot event scheduling."
  alias Spire.{Condition, Power, Program, Quantity, Reactions, Target}
  @enforce_keys [:owner, :power, :remaining, :expiry, :activation]
  defstruct [:owner, :power, :remaining, :expiry, :activation]
  @type t :: %__MODULE__{}

  def new(
        owner,
        %Power{} = power,
        %Quantity{unit: :count} = remaining,
        expiry,
        activation \\ :each_tick
      ) do
    unless Target.valid?(owner) and activation in [:each_tick, :expiry_only, :except_final] and
             length(power.triggers) == 1 and power.active == nil and power.hp_loss_cap == nil and
             power.card_rules == [] and power.hit_bonuses == [] and power.card_block_bonus == nil and
             power.card_bonuses == [] and
             power.reset_retention == [] and not power.skip_end_turn_discard and
             is_nil(power.lethal_revival) and power.restriction == nil and
             power.duration == :combat,
           do:
             raise(
               ArgumentError,
               "timed Powers require one callback without stacked passive policies"
             )

    [trigger] = power.triggers

    unless trigger.event in [:turn_start, :turn_end] and
             trigger.condition == Condition.all([]) and
             trigger.resolution_condition == Condition.all([]) and
             trigger.max_per_turn == nil and trigger.max_per_combat == nil,
           do: raise(ArgumentError, "timed Power guards belong inside the callback body")

    _ = Program.mechanics(expiry)

    %__MODULE__{
      owner: owner,
      power: power,
      remaining: remaining,
      expiry: expiry,
      activation: activation
    }
  end

  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        remaining: Quantity.bind_targets(rule.remaining, bindings),
        expiry: Program.bind_targets(rule.expiry, bindings)
    }

  def bind_context(rule, context),
    do: %{
      rule
      | remaining: Quantity.bind_context(rule.remaining, context),
        expiry: Program.bind_context(rule.expiry, context)
    }

  def mechanics(rule),
    do: %{
      op: :timed_power,
      owner: Target.mechanics(rule.owner),
      power: Power.mechanics(rule.power),
      remaining: Quantity.mechanics(rule.remaining),
      unit: :rounds,
      activation: rule.activation,
      expiry: Program.mechanics(rule.expiry),
      instances: :independent,
      tick: :chosen_ability_resolution
    }

  def resolve(state, rule) do
    remaining = Quantity.evaluate(rule.remaining, state)
    unless remaining > 0, do: raise(ArgumentError, "timed Power duration must be positive")
    trigger = Power.bind(hd(rule.power.triggers), rule.owner, 1)

    callback =
      if rule.activation == :each_tick or
           (rule.activation == :expiry_only and remaining == 1) or
           (rule.activation == :except_final and remaining > 1),
         do: trigger.body,
         else: Program.sequence([])

    tail =
      if remaining == 1,
        do: rule.expiry,
        else: %{rule | remaining: Quantity.literal(:count, remaining - 1)}

    trigger = %{trigger | body: Program.sequence([callback, tail])}
    {next, id} = Reactions.schedule(state, trigger)
    {next, mechanics(rule) |> Map.put(:id, id) |> Map.put(:remaining_rounds, remaining)}
  end
end
