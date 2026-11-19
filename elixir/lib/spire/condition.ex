defmodule Spire.Condition do
  @moduledoc "Typed predicates over resource expressions; preserved in model input."
  alias Spire.Quantity
  @comparisons [:eq, :lt, :lte, :gt, :gte]
  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]
  @type t :: %__MODULE__{op: atom(), arguments: list()}

  def compare(op, %Quantity{unit: unit} = left, %Quantity{unit: unit} = right)
      when op in @comparisons,
      do: %__MODULE__{op: op, arguments: [left, right]}

  def all(conditions) when is_list(conditions) do
    true = Enum.all?(conditions, &is_struct(&1, __MODULE__))
    %__MODULE__{op: :all, arguments: conditions}
  end

  def any(conditions) when is_list(conditions) do
    true = Enum.all?(conditions, &is_struct(&1, __MODULE__))
    %__MODULE__{op: :any, arguments: conditions}
  end

  def negate(%__MODULE__{} = condition), do: %__MODULE__{op: :not, arguments: [condition]}

  def bind(%__MODULE__{} = condition, amount) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind(nested, amount)
        %Quantity{} = quantity -> Quantity.bind(quantity, amount)
      end)

    %{condition | arguments: arguments}
  end

  def bind_targets(%__MODULE__{} = condition, bindings) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind_targets(nested, bindings)
        %Quantity{} = quantity -> Quantity.bind_targets(quantity, bindings)
      end)

    %{condition | arguments: arguments}
  end

  def bind_play(%__MODULE__{} = condition, context) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind_play(nested, context)
        %Quantity{} = quantity -> Quantity.bind_play(quantity, context)
      end)

    %{condition | arguments: arguments}
  end

  def evaluate(%__MODULE__{op: :all, arguments: conditions}, state),
    do: Enum.all?(conditions, &evaluate(&1, state))

  def evaluate(%__MODULE__{op: :any, arguments: conditions}, state),
    do: Enum.any?(conditions, &evaluate(&1, state))

  def evaluate(%__MODULE__{op: :not, arguments: [condition]}, state),
    do: not evaluate(condition, state)

  def evaluate(%__MODULE__{op: op, arguments: [left, right]}, state) when op in @comparisons do
    left = Quantity.evaluate(left, state)
    right = Quantity.evaluate(right, state)

    case op do
      :eq -> left == right
      :lt -> left < right
      :lte -> left <= right
      :gt -> left > right
      :gte -> left >= right
    end
  end

  def mechanics(%__MODULE__{op: op, arguments: arguments}) do
    arguments =
      Enum.map(arguments, fn
        %__MODULE__{} = condition -> mechanics(condition)
        %Quantity{} = quantity -> Quantity.mechanics(quantity)
      end)

    %{op: op, arguments: arguments}
  end
end
