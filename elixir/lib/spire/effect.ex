defmodule Spire.Effect do
  @moduledoc "Atomic typed operation; shared by every content source."
  alias Spire.{Quantity, Target}
  @enforce_keys [:op, :target, :amount]
  defstruct [:op, :target, :amount]
  @type t :: %__MODULE__{op: atom(), target: Target.t(), amount: Quantity.t()}

  def damage(target, %Quantity{unit: :damage} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :damage, target: target, amount: amount}

  def gain_block(target, %Quantity{unit: :block} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :gain_block, target: target, amount: amount}

  def lose_block(target, %Quantity{unit: :block} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :lose_block, target: target, amount: amount}

  def lose_hp(target, %Quantity{unit: :hp} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :lose_hp, target: target, amount: amount}

  def heal(target, %Quantity{unit: :hp} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :heal, target: target, amount: amount}

  def gain_energy(target, %Quantity{unit: :energy} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :gain_energy, target: target, amount: amount}

  def spend_energy(target, %Quantity{unit: :energy} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :spend_energy, target: target, amount: amount}

  def lose_energy(target, %Quantity{unit: :energy} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :lose_energy, target: target, amount: amount}

  def draw(target, %Quantity{unit: :count} = amount)
      when is_binary(target) or target in [{:binding, :self}, {:binding, :target}],
      do: %__MODULE__{op: :draw, target: target, amount: amount}

  def mechanics(%__MODULE__{} = effect) do
    %{
      op: effect.op,
      target: Target.mechanics(effect.target),
      amount: Quantity.mechanics(effect.amount)
    }
  end

  def bind_targets(%__MODULE__{} = effect, bindings),
    do: %{
      effect
      | target: Target.bind(effect.target, bindings),
        amount: Quantity.bind_targets(effect.amount, bindings)
    }
end
