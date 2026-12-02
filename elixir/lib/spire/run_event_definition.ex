defmodule Spire.RunEventDefinition do
  @moduledoc "Immutable staged Event options and typed run effects."

  alias Spire.{EncounterReward, Quantity}

  defmodule Option do
    @moduledoc false
    @enforce_keys [:key, :effects]
    defstruct [
      :key,
      :effects,
      :next_stage,
      :required_relic,
      :required_potion,
      :die_success,
      :revealed_card_slot,
      :encounter,
      :combat_reward,
      :excluded_character,
      stage: "intro",
      min_gold: 0,
      min_transforms: 0,
      min_upgrades: 0,
      min_cards: 0,
      min_relics: 0,
      min_potions: 0,
      die_faces: [],
      no_removable_revealed: false,
      encounter_room: false,
      opens_shop: false
    ]
  end

  defmodule Rule do
    @moduledoc false
    @enforce_keys [:op, :amount]
    defstruct [
      :op,
      :amount,
      :card_tag,
      :card_rarity,
      :die_success,
      :relic,
      :character,
      rarities: []
    ]
  end

  @enforce_keys [:key, :options]
  defstruct [
    :key,
    :options,
    :first_skip_option,
    reveal_cards: 0,
    select_relic: nil,
    locks_relic_activation: false,
    first_floor_skip: false
  ]

  def new(key, options, settings \\ []) do
    struct!(__MODULE__, [key: key, options: options] ++ settings)
  end

  def lock_relic_activation(%__MODULE__{} = definition),
    do: %{definition | locks_relic_activation: true}

  def option(key, effects, settings \\ []) do
    struct!(Option, [key: key, effects: effects] ++ settings)
  end

  def rule(op, amount, settings \\ []) do
    unit =
      case op do
        :damage -> :damage
        op when op in [:heal, :heal_full, :lose_hp, :gain_max_hp, :lose_max_hp] -> :hp
        op when op in [:gain_gold, :lose_gold, :lose_all_gold, :trade_relic] -> :gold
        op when op in [:roll, :quick_roll] -> :die_face
        _ -> :count
      end

    struct!(Rule, [op: op, amount: Quantity.literal(unit, amount)] ++ settings)
  end

  def observe_option(option) do
    %{
      key: option.key,
      stage: option.stage,
      next_stage: option.next_stage,
      effects: Enum.map(option.effects, &observe_rule/1),
      min_gold: Quantity.mechanics(Quantity.literal(:gold, option.min_gold)),
      requirements: %{
        cards: count(option.min_cards),
        upgrades: count(option.min_upgrades),
        transforms: count(option.min_transforms),
        relics: count(option.min_relics),
        potions: count(option.min_potions),
        die_faces:
          Enum.map(option.die_faces, &Quantity.mechanics(Quantity.literal(:die_face, &1))),
        die_success: option.die_success,
        revealed_card_slot: option.revealed_card_slot,
        no_removable_revealed: option.no_removable_revealed
      },
      encounter: not is_nil(option.encounter),
      encounter_kind: encounter_kind(option.encounter),
      encounter_room: option.encounter_room,
      combat_reward:
        if(option.combat_reward, do: EncounterReward.mechanics(option.combat_reward)),
      opens_shop: option.opens_shop
    }
  end

  defp count(value), do: Quantity.mechanics(Quantity.literal(:count, value))

  defp encounter_kind(encounters) when is_list(encounters), do: :boss
  defp encounter_kind(kind), do: kind

  def observe_rule(rule) do
    rule
    |> Map.from_struct()
    |> Map.update!(:amount, &Quantity.mechanics/1)
  end
end
