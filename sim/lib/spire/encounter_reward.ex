defmodule Spire.EncounterReward do
  @moduledoc "Rewards printed or recorded for an encounter and their run-level choices."
  alias Spire.{PotionReward, Quantity, RunItemEffect}

  @item_fields [potion: :potion, relic: :relic, upgrade: :upgrade, normal: :card_reward]
  @enforce_keys [:key]
  defstruct [:key, gold: 0, potion: false, relic: false, upgrade: false, card_reward: false]

  def validate!(%__MODULE__{} = reward) do
    unless is_binary(reward.key) and reward.key != "" and is_integer(reward.gold) and
             reward.gold >= 0 and
             Enum.all?(@item_fields, fn {_kind, field} ->
               is_boolean(Map.fetch!(reward, field))
             end),
           do: raise(ArgumentError, "invalid encounter reward")

    reward
  end

  def for_combat(nil, _bosses, _ascension), do: nil

  def for_combat(%__MODULE__{} = reward, bosses, ascension)
      when bosses != [] and ascension >= 10,
      do: %{reward | gold: max(0, reward.gold - 1)}

  def for_combat(%__MODULE__{} = reward, _bosses, _ascension), do: reward

  def item_kinds, do: Keyword.keys(@item_fields)
  def items(reward), do: for({kind, field} <- @item_fields, Map.fetch!(reward, field), do: kind)

  def reveal_rule(:potion, owner), do: PotionReward.new(owner, Quantity.literal(:count, 1))

  def reveal_rule(:relic, _owner),
    do: RunItemEffect.new(:relic_offer, Quantity.literal(:count, 1))

  def reveal_rule(:upgrade, _owner),
    do: RunItemEffect.new(:upgrade_cards, Quantity.literal(:count, 1))

  def reveal_rule(:normal, _owner),
    do: RunItemEffect.new(:normal_packs, Quantity.literal(:count, 1))

  def mechanics(%__MODULE__{} = reward) do
    %{
      gold: Quantity.mechanics(Quantity.literal(:gold, reward.gold)),
      potion: reward.potion,
      relic: reward.relic,
      upgrade: reward.upgrade
    }
    |> then(fn mechanics ->
      if reward.card_reward, do: Map.put(mechanics, :card_reward, true), else: mechanics
    end)
  end
end
