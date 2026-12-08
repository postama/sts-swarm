defmodule Spire.Effect do
  @moduledoc "Atomic typed operation; shared by every content source."
  alias Spire.{EnemySelection, Poison, Quantity, Resolver, RNG, Target}
  import Spire.Target, only: [is_target: 1]
  @enforce_keys [:op, :target, :amount]
  defstruct [:op, :target, :amount, :source]

  @type t :: %__MODULE__{
          op: atom(),
          target: Target.t() | EnemySelection.t(),
          amount: Quantity.t(),
          source: Target.t() | nil
        }

  def damage(target, %Quantity{unit: :damage} = amount)
      when is_target(target) or is_struct(target, EnemySelection),
      do: %__MODULE__{op: :damage, target: target, amount: amount}

  def damage_from(source, target, %Quantity{unit: :damage} = amount)
      when is_target(source),
      do: %{damage(target, amount) | source: source}

  def gain_block(target, %Quantity{unit: :block} = amount)
      when is_target(target) or is_struct(target, EnemySelection),
      do: %__MODULE__{op: :gain_block, target: target, amount: amount}

  @doc "A printed card Block grant, including the owner's live passive card bonus."
  def gain_card_block(target, %Quantity{unit: :block} = amount) when is_target(target),
    do: gain_block(target, Quantity.add(amount, Quantity.resource(target, :card_block_bonus)))

  def lose_block(target, %Quantity{unit: :block} = amount)
      when is_target(target) or is_struct(target, EnemySelection),
      do: %__MODULE__{op: :lose_block, target: target, amount: amount}

  def lose_hp(target, %Quantity{unit: :hp} = amount)
      when is_target(target) or is_struct(target, EnemySelection),
      do: %__MODULE__{op: :lose_hp, target: target, amount: amount}

  @doc "Defeats an enemy at or below a live HP threshold without damage or HP-loss facts."
  def defeat_if_hp_at_most(target, %Quantity{unit: :hp} = threshold) when is_target(target),
    do: %__MODULE__{op: :defeat_if_hp_at_most, target: target, amount: threshold}

  def heal(target, %Quantity{unit: :hp} = amount)
      when is_target(target) or is_struct(target, EnemySelection),
      do: %__MODULE__{op: :heal, target: target, amount: amount}

  def gain_gold(target, %Quantity{unit: :gold} = amount) when is_target(target),
    do: %__MODULE__{op: :gain_gold, target: target, amount: amount}

  def lose_gold(target, %Quantity{unit: :gold} = amount) when is_target(target),
    do: %__MODULE__{op: :lose_gold, target: target, amount: amount}

  def gain_energy(target, %Quantity{unit: :energy} = amount)
      when is_target(target),
      do: %__MODULE__{op: :gain_energy, target: target, amount: amount}

  def spend_energy(target, %Quantity{unit: :energy} = amount)
      when is_target(target),
      do: %__MODULE__{op: :spend_energy, target: target, amount: amount}

  def lose_energy(target, %Quantity{unit: :energy} = amount)
      when is_target(target),
      do: %__MODULE__{op: :lose_energy, target: target, amount: amount}

  def draw(target, %Quantity{unit: :count} = amount)
      when is_target(target),
      do: %__MODULE__{op: :draw, target: target, amount: amount}

  def gain_miracles(target, %Quantity{unit: :count} = amount) when is_target(target),
    do: %__MODULE__{op: :gain_miracles, target: target, amount: amount}

  def spend_miracles(target, %Quantity{unit: :count} = amount) when is_target(target),
    do: %__MODULE__{op: :spend_miracles, target: target, amount: amount}

  def mechanics(%__MODULE__{} = effect) do
    node = %{
      op: effect.op,
      target: target_mechanics(effect.target),
      amount: Quantity.mechanics(effect.amount)
    }

    cond do
      effect.source ->
        Map.put(node, :source, Target.mechanics(effect.source))

      effect.op == :reroll_enemy_die ->
        Map.merge(node, %{scope: :enemy_intents, retriggers_lock: false})

      effect.op == :apply_poison and is_struct(effect.target, EnemySelection) ->
        Map.put(node, :scarce_allocation, :random_target_order)

      true ->
        node
    end
  end

  def roll_die(
        target,
        %Quantity{unit: :count, expression: {:literal, 6}} = sides \\ Quantity.literal(:count, 6)
      ) do
    unless Target.valid?(target), do: raise(ArgumentError, "invalid die owner")
    %__MODULE__{op: :roll_die, target: target, amount: sides}
  end

  def reroll_enemy_die(
        target,
        %Quantity{unit: :count, expression: {:literal, 6}} = sides \\ Quantity.literal(:count, 6)
      ) do
    unless Target.valid?(target), do: raise(ArgumentError, "invalid reroll owner")
    %__MODULE__{op: :reroll_enemy_die, target: target, amount: sides}
  end

  def gain_strength(target, %Quantity{unit: :strength} = amount),
    do: status(:gain_strength, target, amount)

  def lose_strength(target, %Quantity{unit: :strength} = amount),
    do: status(:lose_strength, target, amount)

  def apply_weak(target, %Quantity{unit: :weak} = amount), do: status(:apply_weak, target, amount)

  def remove_weak(target, %Quantity{unit: :weak} = amount),
    do: status(:remove_weak, target, amount)

  def apply_vulnerable(target, %Quantity{unit: :vulnerable} = amount),
    do: status(:apply_vulnerable, target, amount)

  def remove_vulnerable(target, %Quantity{unit: :vulnerable} = amount),
    do: status(:remove_vulnerable, target, amount)

  def apply_poison(target, %Quantity{unit: :poison} = amount),
    do: status(:apply_poison, target, amount)

  defp status(op, target, amount) do
    unless Target.valid?(target) or is_struct(target, EnemySelection),
      do: raise(ArgumentError, "invalid status target")

    %__MODULE__{op: op, target: target, amount: amount}
  end

  def bind_targets(%__MODULE__{} = effect, bindings),
    do: %{
      effect
      | target: bind_target(effect.target, bindings),
        source: if(effect.source, do: Target.bind(effect.source, bindings)),
        amount: Quantity.bind_targets(effect.amount, bindings)
    }

  defp target_mechanics(%EnemySelection{} = selection), do: EnemySelection.mechanics(selection)
  defp target_mechanics(target), do: Target.mechanics(target)

  defp bind_target(%EnemySelection{} = selection, bindings),
    do: EnemySelection.bind_targets(selection, bindings)

  defp bind_target(target, bindings), do: Target.bind(target, bindings)

  def selection_uncertain?(state, %{op: :apply_poison} = rule) do
    targets = EnemySelection.resolve(state, rule.target)
    amount = Quantity.evaluate(rule.amount, state)
    remaining = Poison.remaining(state)
    length(targets) > 1 and remaining > 0 and amount * length(targets) > remaining
  end

  def selection_uncertain?(_state, _rule), do: false

  def selection_chance(state, rule),
    do:
      Map.merge(mechanics(rule), %{
        targets: EnemySelection.resolve(state, rule.target),
        amount_per_target: Quantity.evaluate(rule.amount, state),
        pool_remaining: Poison.remaining(state)
      })

  def resolve_selection(state, rule) do
    targets = EnemySelection.resolve(state, rule.target)
    amount = Quantity.literal(rule.amount.unit, Quantity.evaluate(rule.amount, state))

    {targets, state, prefix} =
      if selection_uncertain?(state, rule) do
        {order, rng} = RNG.shuffle(state.rng, targets)

        {order, %{state | rng: rng},
         [
           %{
             op: :allocate_poison,
             policy: :random_target_order,
             target_order: order,
             amount_per_target: Quantity.evaluate(amount, state),
             pool_remaining: Poison.remaining(state)
           }
         ]}
      else
        {targets, state, []}
      end

    effects = Enum.map(targets, &%{rule | target: &1, amount: amount})
    {next, results} = Resolver.resolve_batch(state, effects)
    {next, prefix ++ results}
  end
end
