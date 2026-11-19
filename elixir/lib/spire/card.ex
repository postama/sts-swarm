defmodule Spire.Card do
  @moduledoc "Immutable base card rules. Identity is excluded from mechanic representation."
  alias Spire.{Program, Quantity}
  @enforce_keys [:key, :cost, :kind, :body]
  defstruct [
    :key,
    :cost,
    :kind,
    :body,
    :upgrade,
    :rarity,
    :character,
    target: :none,
    destination: :discard,
    playable: true,
    retain: false,
    tags: [],
    contains_strike: false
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

    unless card.rarity in [nil, :basic, :common, :uncommon, :rare, :special, :curse] and
             card.character in [nil, :ironclad, :silent, :defect, :watcher] and
             is_boolean(card.contains_strike) and
             is_list(card.tags) and length(Enum.uniq(card.tags)) == length(card.tags) and
             Enum.all?(
               card.tags,
               &(&1 in [:starter_strike, :claw_2, :starter_defend, :board_game_status, :shiv])
             ) and
             (is_nil(card.upgrade) or
                (is_struct(card.upgrade, __MODULE__) and
                   card.upgrade.key != key and is_nil(card.upgrade.upgrade))) do
      raise ArgumentError, "invalid card metadata or upgrade"
    end

    bindings =
      if card.target == :enemy, do: %{self: "owner", target: "enemy"}, else: %{self: "owner"}

    bindings = Map.put(bindings, :source_card, "physical-card")

    _ = Program.bind_targets(body, bindings)
    _ = Quantity.bind_targets(cost, bindings)
    %{card | tags: Enum.sort(card.tags)}
  end

  def mechanics(%__MODULE__{} = card) do
    %{
      cost: Quantity.mechanics(card.cost),
      kind: card.kind,
      body: Program.mechanics(card.body),
      target: card.target,
      destination: card.destination,
      playable: card.playable,
      retain: card.retain,
      rarity: card.rarity,
      character: card.character,
      tags: card.tags,
      contains_strike: card.contains_strike,
      upgrade: if(is_nil(card.upgrade), do: nil, else: mechanics(card.upgrade))
    }
  end

  def upgraded(%__MODULE__{upgrade: nil}), do: raise(ArgumentError, "card has no further upgrade")
  def upgraded(%__MODULE__{upgrade: upgrade}), do: upgrade
end
