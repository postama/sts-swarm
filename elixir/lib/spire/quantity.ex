defmodule Spire.Quantity do
  @moduledoc "Typed numerical expressions shared by execution and mechanic representation."
  alias Spire.State
  @units [:damage, :hp, :block, :energy, :count]
  @resource_units %{hp: :hp, max_hp: :hp, block: :block, energy: :energy}
  @enforce_keys [:unit, :expression]
  defstruct [:unit, :expression]
  @type unit :: :damage | :hp | :block | :energy | :count
  @type t :: %__MODULE__{unit: unit(), expression: tuple()}

  def literal(unit, value) when unit in @units and is_integer(value) and value >= 0 do
    %__MODULE__{unit: unit, expression: {:literal, value}}
  end

  def resource(actor_id, resource)
      when is_binary(actor_id) and is_map_key(@resource_units, resource) do
    %__MODULE__{
      unit: Map.fetch!(@resource_units, resource),
      expression: {:resource, actor_id, resource}
    }
  end

  @doc "Explicitly interprets a resource quantity as another unit (e.g. Block as damage)."
  def as(unit, %__MODULE__{} = quantity) when unit in @units do
    %__MODULE__{unit: unit, expression: {:as, quantity}}
  end

  def add(%__MODULE__{unit: unit} = left, %__MODULE__{unit: unit} = right) do
    %__MODULE__{unit: unit, expression: {:add, left, right}}
  end

  def scale(%__MODULE__{unit: unit} = quantity, factor) when is_integer(factor) and factor >= 0 do
    %__MODULE__{unit: unit, expression: {:scale, quantity, factor}}
  end

  def evaluate(%__MODULE__{expression: {:literal, value}}, %State{}), do: value

  def evaluate(%__MODULE__{expression: {:resource, id, resource}}, state),
    do: state |> State.actor!(id) |> Map.fetch!(resource)

  def evaluate(%__MODULE__{expression: {:as, quantity}}, state), do: evaluate(quantity, state)

  def evaluate(%__MODULE__{expression: {:add, left, right}}, state),
    do: evaluate(left, state) + evaluate(right, state)

  def evaluate(%__MODULE__{expression: {:scale, quantity, factor}}, state),
    do: evaluate(quantity, state) * factor

  @doc "Lossless structural model input; quantities stay numeric and retain their units."
  def mechanics(%__MODULE__{unit: unit, expression: expression}) do
    node =
      case expression do
        {:literal, value} -> %{op: :literal, value: value}
        {:resource, id, resource} -> %{op: :resource, actor: id, resource: resource}
        {:as, quantity} -> %{op: :as, input: mechanics(quantity)}
        {:add, left, right} -> %{op: :add, left: mechanics(left), right: mechanics(right)}
        {:scale, quantity, factor} -> %{op: :scale, input: mechanics(quantity), factor: factor}
      end

    Map.put(node, :unit, unit)
  end
end
