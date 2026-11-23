defmodule Spire.CardRef do
  @moduledoc "A physical card-copy ID or a typed card binding, distinct from actor targets."
  @bindings [:source, :chosen, :drawn]
  @type t :: String.t() | {:card_binding, :source | :chosen | :drawn}
  def relative(name) when name in @bindings, do: {:card_binding, name}
  def valid?(copy) when is_binary(copy), do: true
  def valid?({:card_binding, name}) when name in @bindings, do: true
  def valid?(_), do: false
  def bind(copy, _bindings) when is_binary(copy), do: copy

  def bind({:card_binding, name}, bindings) when name in @bindings do
    key =
      case name do
        :source -> :source_card
        :chosen -> :chosen_card
        :drawn -> :drawn_card
      end

    case Map.fetch!(bindings, key) do
      copy when is_binary(copy) -> copy
      {:card_binding, ^name} = deferred when name in [:chosen, :drawn] -> deferred
      _ -> raise ArgumentError, "card binding must resolve to a physical-copy ID"
    end
  end

  def mechanics(copy) when is_binary(copy), do: copy
  def mechanics({:card_binding, name}) when name in @bindings, do: %{binding: name}
end
