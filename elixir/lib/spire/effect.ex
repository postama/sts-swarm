defmodule Spire.Effect do
  @moduledoc "Atomic typed operation; shared by every content source."
  alias Spire.{Quantity, Target}
  @enforce_keys [:op, :target, :amount]
  defstruct [:op, :target, :amount]
  @type t :: %__MODULE__{op: atom(), target: Target.t(), amount: Quantity.t()}

  def damage(target, %Quantity{unit: :damage} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :damage, target: target, amount: amount}

  def gain_block(target, %Quantity{unit: :block} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :gain_block, target: target, amount: amount}

  def lose_block(target, %Quantity{unit: :block} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :lose_block, target: target, amount: amount}

  def lose_hp(target, %Quantity{unit: :hp} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :lose_hp, target: target, amount: amount}

  def heal(target, %Quantity{unit: :hp} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :heal, target: target, amount: amount}

  def gain_energy(target, %Quantity{unit: :energy} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :gain_energy, target: target, amount: amount}

  def spend_energy(target, %Quantity{unit: :energy} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :spend_energy, target: target, amount: amount}

  def lose_energy(target, %Quantity{unit: :energy} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :lose_energy, target: target, amount: amount}

  def draw(target, %Quantity{unit: :count} = amount)
      when is_binary(target) or
             target in [{:binding, :self}, {:binding, :target}, {:binding, :chosen_enemy}],
      do: %__MODULE__{op: :draw, target: target, amount: amount}

  def mechanics(%__MODULE__{} = effect) do
    %{
      op: effect.op,
      target: Target.mechanics(effect.target),
      amount: Quantity.mechanics(effect.amount)
    }
  end

  def roll_die(
        target,
        %Quantity{unit: :count, expression: {:literal, 6}} = sides \\ Quantity.literal(:count, 6)
      ) do
    unless Target.valid?(target), do: raise(ArgumentError, "invalid die owner")
    %__MODULE__{op: :roll_die, target: target, amount: sides}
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
    unless Target.valid?(target), do: raise(ArgumentError, "invalid status target")
    %__MODULE__{op: op, target: target, amount: amount}
  end

  def bind_targets(%__MODULE__{} = effect, bindings),
    do: %{
      effect
      | target: Target.bind(effect.target, bindings),
        amount: Quantity.bind_targets(effect.amount, bindings)
    }
end
