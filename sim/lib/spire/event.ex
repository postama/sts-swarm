defmodule Spire.Event do
  @moduledoc "Typed facts produced by execution, before deferred abilities resolve."
  alias Spire.Quantity

  @types [
    :block_gained,
    :strength_gained,
    :stance_changed,
    :debuff_applied,
    :block_broken,
    :hp_lost,
    :damage_hp_lost,
    :actor_defeated,
    :hit_dealt,
    :hit_received,
    :hit_hp_lost,
    :hit_hp_damage_dealt,
    :attack_hit_hp_lost,
    :attack_hp_damage_dealt,
    :healed,
    :energy_gained,
    :card_drawn,
    :scry,
    :scry_discarded,
    :draw_pile_shuffled,
    :card_played,
    :attack_played,
    :skill_played,
    :power_played,
    :card_exhausted,
    :card_discarded,
    :manual_card_discarded,
    :discard_action,
    :card_moved,
    :card_turn_end,
    :turn_start,
    :turn_start_before_draw,
    :turn_end,
    :combat_start,
    :combat_end,
    :enemy_turn_start,
    :enemy_turn_end,
    :die_locked,
    :activate_item
  ]
  @enforce_keys [:type, :actor, :amount]
  defstruct [:type, :actor, :amount, :card, :target, :card_traits]

  @type t :: %__MODULE__{
          type: atom(),
          actor: String.t(),
          amount: Quantity.t(),
          card: String.t() | nil,
          target: String.t() | nil
        }
  def types, do: @types

  @doc "Captures immutable source traits without retaining a definition's identity or executable body."
  def with_card_definition(%__MODULE__{card: copy} = event, %Spire.Card{} = card)
      when is_binary(copy) do
    traits = Map.take(Map.from_struct(card), [:kind, :tags] ++ Spire.CardFilter.flags())
    %{event | card_traits: traits}
  end

  def new(type, actor, %Quantity{expression: {:literal, _}} = amount, card \\ nil, target \\ nil)
      when type in @types and is_binary(actor) and (is_binary(card) or is_nil(card)) and
             (is_nil(target) or
                (type in [
                   :hit_dealt,
                   :hit_hp_lost,
                   :hit_hp_damage_dealt,
                   :attack_hit_hp_lost,
                   :attack_hp_damage_dealt
                 ] and
                   is_binary(target))),
      do: build(type, actor, amount, card, target)

  def unit(type) when type in [:block_gained, :block_broken], do: :block

  def unit(type)
      when type in [
             :hp_lost,
             :damage_hp_lost,
             :hit_hp_lost,
             :hit_hp_damage_dealt,
             :attack_hit_hp_lost,
             :attack_hp_damage_dealt,
             :healed
           ],
      do: :hp

  def unit(:energy_gained), do: :energy
  def unit(:strength_gained), do: :strength
  def unit(:die_locked), do: :die_face
  def unit(type) when type in [:hit_dealt, :hit_received], do: :damage
  def unit(type) when type in @types, do: :count

  defp build(type, actor, amount, card, target) do
    unless amount.unit == unit(type),
      do: raise(ArgumentError, "event quantity has incompatible units")

    %__MODULE__{type: type, actor: actor, amount: amount, card: card, target: target}
  end

  @doc "Hit facts distinguish actual HP loss from the nominal damage before Block."
  def from_hit(source, %{target: target, amount: amount, hp_lost: hp_lost}) do
    hits = [
      new(:hit_dealt, source, Quantity.literal(:damage, amount), nil, target),
      new(:hit_received, target, Quantity.literal(:damage, amount))
    ]

    if hp_lost > 0 do
      lost = Quantity.literal(:hp, hp_lost)

      hits ++
        [
          new(:hit_hp_lost, target, lost, nil, source),
          new(:hit_hp_damage_dealt, source, lost, nil, target)
        ]
    else
      hits
    end
  end

  def from_attack_hit(source, %{target: target, hp_lost: lost}) when lost > 0,
    do: [new(:attack_hit_hp_lost, target, Quantity.literal(:hp, lost), nil, source)]

  def from_attack_hit(_source, _result), do: []

  def from_consequence(%{op: :damage} = result) do
    block_events =
      if result.before.block > 0 and result.after.block == 0 do
        [new(:block_broken, result.target, Quantity.literal(:block, result.before.block))]
      else
        []
      end

    responses =
      result
      |> Map.get(:damage_responses, [])
      |> Enum.flat_map(&from_consequence(&1.block))

    hp_events(result, true) ++ defeat_events(result) ++ block_events ++ responses
  end

  def from_consequence(%{op: :lose_hp} = result),
    do: hp_events(result, false) ++ defeat_events(result)

  def from_consequence(%{op: :defeat_if_hp_at_most} = result), do: defeat_events(result)

  def from_consequence(%{op: :gain_block} = result),
    do: positive(:block_gained, result.target, :block, result.block_gained)

  def from_consequence(%{op: :heal} = result),
    do: positive(:healed, result.target, :hp, result.hp_gained)

  def from_consequence(%{op: :gain_energy} = result),
    do: positive(:energy_gained, result.target, :energy, result.energy_change)

  def from_consequence(%{op: :gain_strength} = result),
    do: positive(:strength_gained, result.target, :strength, result.change)

  def from_consequence(%{op: op} = result)
      when op in [:apply_weak, :apply_vulnerable, :apply_poison],
      do: positive(:debuff_applied, result.target, :count, result.change)

  # Draw records its events internally at each intermediate state.
  def from_consequence(_), do: []

  defp defeat_events(%{defeated: true} = result),
    do: [new(:actor_defeated, result.target, Quantity.literal(:count, 1))]

  defp defeat_events(_), do: []

  defp hp_events(result, damage?) do
    positive(:hp_lost, result.target, :hp, result.hp_lost) ++
      if damage?, do: positive(:damage_hp_lost, result.target, :hp, result.hp_lost), else: []
  end

  defp positive(event, actor, unit, value),
    do: if(value > 0, do: [new(event, actor, Quantity.literal(unit, value))], else: [])
end
