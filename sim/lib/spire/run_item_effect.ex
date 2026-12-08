defmodule Spire.RunItemEffect do
  @moduledoc "A typed run effect alongside shared combat resource effects."
  alias Spire.{CardFilter, Quantity}

  @card_ops [:remove_cards, :upgrade_cards, :transform_cards, :upgrade_first]
  @reward_ops [
    :normal_packs,
    :rare_offer,
    :relic_offer,
    :colorless_offer,
    :boss_offer,
    :gain_curses,
    :gold_offer
  ]
  @policies [:block_rest, :block_smith, :block_curses, :redraw_for_purchase, :ignore_paths]
  @ops @card_ops ++
         @reward_ops ++ @policies ++ [:set_max_hp, :jump_rooms, :upgrade_obtained, :courier]
  def operations, do: @ops

  @enforce_keys [:op]
  defstruct [:op, :amount, :filter, minimum: 0]

  def new(op, amount \\ nil, options \\ []) when op in @ops do
    effect = struct!(__MODULE__, Keyword.merge(options, op: op, amount: amount))

    valid_amount =
      cond do
        op in @policies or op == :courier -> is_nil(amount)
        op == :set_max_hp -> match?(%Quantity{unit: :hp}, amount)
        op == :gold_offer -> match?(%Quantity{unit: :gold}, amount)
        true -> match?(%Quantity{unit: :count}, amount)
      end

    unless valid_amount and is_integer(effect.minimum) and effect.minimum >= 0 and
             (is_nil(effect.filter) or is_struct(effect.filter, CardFilter)) and
             (op != :upgrade_obtained or is_struct(effect.filter, CardFilter)),
           do: raise(ArgumentError, "invalid run item effect")

    effect
  end

  def mechanics(effect) do
    %{
      op: effect.op,
      amount: if(effect.amount, do: Quantity.mechanics(effect.amount)),
      filter: if(effect.filter, do: CardFilter.mechanics(effect.filter)),
      minimum: Quantity.mechanics(Quantity.literal(:count, effect.minimum))
    }
  end
end
