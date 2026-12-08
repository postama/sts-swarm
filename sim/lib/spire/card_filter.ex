defmodule Spire.CardFilter do
  @moduledoc "Typed predicates over immutable card traits, never names or definition keys."
  @flags [
    :copyable,
    :replayable,
    :copyable_by_history,
    :recoverable_from_exhaust,
    :purgeable,
    :playable,
    :retain,
    :ethereal,
    :contains_strike
  ]
  @kinds [:attack, :skill, :power, :status, :curse]
  @rarities [:basic, :common, :uncommon, :rare, :special, :curse]
  @tags [
    :starter_strike,
    :claw_2,
    :starter_defend,
    :board_game_status,
    :shared_status_supply,
    :shiv
  ]
  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]
  @doc "Trait eligibility for an effect that repeats an Attack or Skill; not play permission."
  def replay_eligible do
    all([any([kind(:attack), kind(:skill)]), flag(:copyable), flag(:replayable)])
  end

  @doc "Eligible historical Attack/Skill definition; copying-player current cost is checked separately."
  def history_copy_eligible do
    all([any([kind(:attack), kind(:skill)]), any([flag(:copyable), flag(:copyable_by_history)])])
  end

  def flags, do: @flags
  def kinds, do: @kinds
  def rarities, do: @rarities
  def tags, do: @tags
  def traits(card), do: Map.take(Map.from_struct(card), [:kind, :tags] ++ @flags)

  def validate_traits!(traits) do
    unless is_map(traits) and Enum.sort(Map.keys(traits)) == Enum.sort([:kind, :tags] ++ @flags) and
             traits.kind in @kinds and is_list(traits.tags) and
             traits.tags == Enum.sort(Enum.uniq(traits.tags)) and
             Enum.all?(traits.tags, &(&1 in @tags)) and
             Enum.all?(@flags, &is_boolean(Map.fetch!(traits, &1))),
           do: raise(ArgumentError, "invalid immutable card traits")

    traits
  end

  def tag(tag) when tag in @tags, do: %__MODULE__{op: :tag, arguments: [tag]}

  def flag(name, value \\ true) when name in @flags and is_boolean(value),
    do: %__MODULE__{op: :flag, arguments: [name, value]}

  def kind(kind) when kind in @kinds, do: %__MODULE__{op: :kind, arguments: [kind]}
  def rarity(rarity) when rarity in @rarities, do: %__MODULE__{op: :rarity, arguments: [rarity]}
  def all(filters), do: group(:all, filters)
  def any(filters), do: group(:any, filters)
  def negate(%__MODULE__{} = filter), do: %__MODULE__{op: :not, arguments: [filter]}

  defp group(op, filters) when is_list(filters) do
    unless Enum.all?(filters, &is_struct(&1, __MODULE__)),
      do: raise(ArgumentError, "invalid card filters")

    %__MODULE__{op: op, arguments: filters}
  end

  def evaluate(%__MODULE__{op: :flag, arguments: [name, value]}, card),
    do: Map.fetch!(card, name) == value

  def evaluate(%__MODULE__{op: :kind, arguments: [kind]}, card), do: card.kind == kind

  def evaluate(%__MODULE__{op: :rarity, arguments: [rarity]}, card),
    do: Map.get(card, :rarity) == rarity

  def evaluate(%__MODULE__{op: :tag, arguments: [tag]}, card), do: tag in card.tags

  def evaluate(%__MODULE__{op: :all, arguments: filters}, card),
    do: Enum.all?(filters, &evaluate(&1, card))

  def evaluate(%__MODULE__{op: :any, arguments: filters}, card),
    do: Enum.any?(filters, &evaluate(&1, card))

  def evaluate(%__MODULE__{op: :not, arguments: [filter]}, card), do: not evaluate(filter, card)

  def mechanics(%__MODULE__{op: :flag, arguments: [name, value]}),
    do: %{op: :flag, flag: name, value: value}

  def mechanics(%__MODULE__{op: :kind, arguments: [kind]}), do: %{op: :kind, kind: kind}
  def mechanics(%__MODULE__{op: :rarity, arguments: [rarity]}), do: %{op: :rarity, rarity: rarity}
  def mechanics(%__MODULE__{op: :tag, arguments: [tag]}), do: %{op: :tag, tag: tag}

  def mechanics(%__MODULE__{op: op, arguments: filters}),
    do: %{op: op, arguments: Enum.map(filters, &mechanics/1)}
end
