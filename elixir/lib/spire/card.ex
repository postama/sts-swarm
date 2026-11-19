defmodule Spire.Card do
  @moduledoc "Immutable base card rules. Identity is excluded from mechanic representation."
  alias Spire.{Program, Quantity}
  @enforce_keys [:key, :cost, :kind, :body]
  defstruct [
    :key,
    :cost,
    :kind,
    :body,
    target: :none,
    destination: :discard,
    playable: true,
    retain: false
  ]

  @type t :: %__MODULE__{}

  def new(key, %Quantity{unit: :energy} = cost, kind, body, options \\ []) when is_binary(key) do
    defaults = if kind == :power, do: [destination: :powers], else: []

    card =
      struct!(
        __MODULE__,
        Keyword.merge(defaults ++ options, key: key, cost: cost, kind: kind, body: body)
      )

    unless kind in [:attack, :skill, :power, :status, :curse] and card.target in [:none, :enemy] and
             card.destination in [:discard, :exhaust, :powers, :draw] and
             is_boolean(card.playable) and is_boolean(card.retain) and
             kind == :power == (card.destination == :powers) do
      raise ArgumentError, "invalid card definition"
    end

    bindings =
      if card.target == :enemy, do: %{self: "owner", target: "enemy"}, else: %{self: "owner"}

    _ = Program.bind_targets(body, bindings)
    _ = Quantity.bind_targets(cost, bindings)
    card
  end

  def mechanics(%__MODULE__{} = card) do
    %{
      cost: Quantity.mechanics(card.cost),
      kind: card.kind,
      body: Program.mechanics(card.body),
      target: card.target,
      destination: card.destination,
      playable: card.playable,
      retain: card.retain
    }
  end
end
