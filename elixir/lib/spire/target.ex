defmodule Spire.Target do
  @moduledoc "Typed actor references: concrete instance IDs or definition-relative bindings."
  @bindings [:self, :target, :chosen_enemy]
  @type t :: String.t() | {:binding, :self | :target | :chosen_enemy}

  def relative(name) when name in @bindings, do: {:binding, name}
  def valid?(id) when is_binary(id), do: true
  def valid?({:binding, name}) when name in @bindings, do: true
  def valid?(_), do: false

  def bind(id, _bindings) when is_binary(id), do: id

  def bind({:binding, name}, bindings) when name in @bindings do
    case Map.fetch!(bindings, name) do
      id when is_binary(id) -> id
      {:binding, :chosen_enemy} = reference when name == :chosen_enemy -> reference
      _ -> raise ArgumentError, "actor binding must resolve to an instance ID"
    end
  end

  def mechanics(id) when is_binary(id), do: id
  def mechanics({:binding, name}) when name in @bindings, do: %{binding: name}
end
