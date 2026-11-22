defmodule Spire.PowerRestriction do
  @moduledoc "Typed card-play restrictions, independent of Power stacking and lifetime."
  alias Spire.Quantity
  @enforce_keys [:op]
  defstruct [:op, spend: 1, minimum_to_play: 1, exempt_tags: []]

  @type t :: %__MODULE__{
          op: :block_card_play | :card_play_budget,
          spend: pos_integer(),
          minimum_to_play: pos_integer(),
          exempt_tags: [atom()]
        }

  def block_card_play, do: %__MODULE__{op: :block_card_play}

  def card_play_budget(options \\ []) do
    rule = struct!(__MODULE__, Keyword.put(options, :op, :card_play_budget))
    validate!(rule)
  end

  def validate!(%__MODULE__{} = rule) do
    unless rule.op in [:block_card_play, :card_play_budget] and
             is_integer(rule.spend) and rule.spend > 0 and
             is_integer(rule.minimum_to_play) and rule.minimum_to_play >= rule.spend and
             is_list(rule.exempt_tags) and
             Enum.all?(
               rule.exempt_tags,
               &(&1 in [:starter_strike, :claw_2, :starter_defend, :board_game_status, :shiv])
             ) and
             rule.exempt_tags == Enum.sort(Enum.uniq(rule.exempt_tags)) and
             (rule.op != :block_card_play or rule == block_card_play()),
           do: raise(ArgumentError, "invalid Power restriction")

    rule
  end

  def budget?(%__MODULE__{op: :card_play_budget}), do: true
  def budget?(_), do: false
  def blocked?(nil, _stacks), do: false
  def blocked?(%__MODULE__{op: :block_card_play}, _stacks), do: true

  def blocked?(%__MODULE__{op: :card_play_budget} = rule, stacks),
    do: stacks < rule.minimum_to_play

  def exempt?(rule, card), do: Enum.any?(rule.exempt_tags, &(&1 in card.tags))

  def mechanics(%__MODULE__{op: :block_card_play}), do: %{op: :block_card_play}

  def mechanics(%__MODULE__{op: :card_play_budget} = rule),
    do: %{
      op: :card_play_budget,
      resource: :card_plays_remaining,
      spend: Quantity.mechanics(Quantity.literal(:count, rule.spend)),
      minimum_to_play: Quantity.mechanics(Quantity.literal(:count, rule.minimum_to_play)),
      consume_at: :card_start,
      exempt_tags: rule.exempt_tags
    }
end
