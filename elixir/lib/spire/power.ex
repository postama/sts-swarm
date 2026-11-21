defmodule Spire.Power do
  @moduledoc "Immutable stacked triggered abilities; identity groups applications, never dispatches rules."
  alias Spire.{Condition, HitBonus, Program, Quantity, Target, Trigger}
  @enforce_keys [:key, :triggers]
  defstruct [
    :key,
    :triggers,
    :max_stacks,
    hit_bonuses: [],
    replace_stacks_on_apply: false,
    card_play_budget: false,
    blocks_card_play: false,
    expires_after_end_turn: false
  ]

  @type t :: %__MODULE__{}

  def new(key, triggers, options \\ []) when is_binary(key) and is_list(triggers) do
    max_stacks = Keyword.get(options, :max_stacks)
    hit_bonuses = Keyword.get(options, :hit_bonuses, [])
    blocks_card_play = Keyword.get(options, :blocks_card_play, false)
    expires_after_end_turn = Keyword.get(options, :expires_after_end_turn, false)
    replace_stacks_on_apply = Keyword.get(options, :replace_stacks_on_apply, false)
    card_play_budget = Keyword.get(options, :card_play_budget, false)

    unless Enum.all?(
             Keyword.keys(options),
             &(&1 in [
                 :max_stacks,
                 :hit_bonuses,
                 :blocks_card_play,
                 :expires_after_end_turn,
                 :replace_stacks_on_apply,
                 :card_play_budget
               ])
           ) and
             (is_nil(max_stacks) or (is_integer(max_stacks) and max_stacks > 0)),
           do: raise(ArgumentError, "Power maximum stacks must be a positive integer or nil")

    unless is_list(hit_bonuses) and Enum.all?(hit_bonuses, &is_struct(&1, HitBonus)),
      do: raise(ArgumentError, "Power hit bonuses must be typed modifier definitions")

    unless is_boolean(blocks_card_play) and is_boolean(expires_after_end_turn),
      do: raise(ArgumentError, "Power card-play restriction and end-turn expiry must be booleans")

    unless is_boolean(replace_stacks_on_apply),
      do: raise(ArgumentError, "Power replacement policy must be boolean")

    unless is_boolean(card_play_budget),
      do: raise(ArgumentError, "Power play-budget policy must be boolean")

    Enum.each(hit_bonuses, fn bonus ->
      bonus
      |> HitBonus.bind_targets(%{self: "owner"})
      |> HitBonus.bind_context(%{power_stacks: 1})
    end)

    Enum.each(triggers, fn
      %Trigger{card: nil} = trigger ->
        unless trigger.actor in [nil, Target.relative(:self)],
          do: raise(ArgumentError, "Power event actor must be its owner or unfiltered")

        _ = bind(trigger, "owner", 1)

      _ ->
        raise ArgumentError, "expected an owner-scoped Power trigger"
    end)

    %__MODULE__{
      key: key,
      triggers: triggers,
      max_stacks: max_stacks,
      hit_bonuses: hit_bonuses,
      replace_stacks_on_apply: replace_stacks_on_apply,
      card_play_budget: card_play_budget,
      blocks_card_play: blocks_card_play,
      expires_after_end_turn: expires_after_end_turn
    }
  end

  def bind(trigger, owner, stacks) do
    trigger = Trigger.bind_targets(trigger, %{self: owner})
    context = %{power_stacks: stacks}

    %{
      trigger
      | body: Program.bind_context(trigger.body, context),
        condition: Condition.bind_context(trigger.condition, context),
        resolution_condition: Condition.bind_context(trigger.resolution_condition, context)
    }
  end

  def mechanics(%__MODULE__{} = power),
    do: %{
      triggers: Enum.map(power.triggers, &Trigger.mechanics/1),
      hit_bonuses: Enum.map(power.hit_bonuses, &HitBonus.mechanics/1),
      replace_stacks_on_apply: power.replace_stacks_on_apply,
      card_play_budget: if(power.card_play_budget, do: budget_mechanics(), else: nil),
      blocks_card_play: power.blocks_card_play,
      expires_after_end_turn: power.expires_after_end_turn,
      max_stacks:
        if(is_nil(power.max_stacks),
          do: nil,
          else: Quantity.mechanics(Quantity.literal(:count, power.max_stacks))
        )
    }

  def card_play_blocked?(state, owner),
    do:
      state.powers
      |> Map.get(owner, %{})
      |> Map.values()
      |> Enum.any?(
        &(&1.definition.blocks_card_play or (&1.definition.card_play_budget and &1.stacks == 0))
      )

  def budget_mechanics,
    do: %{
      resource: :card_plays_remaining,
      spend: Quantity.mechanics(Quantity.literal(:count, 1)),
      minimum_to_play: Quantity.mechanics(Quantity.literal(:count, 1)),
      consume_at: :card_start,
      exempt_tags: [:shiv]
    }

  @doc "Captures all live owner-bound passive bonuses without changing state or consulting content IDs."
  def hit_bonus(state, owner, kind \\ :ordinary) when kind in [:ordinary, :shiv_token] do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.filter(fn {_key, entry} -> entry.stacks > 0 end)
    |> Enum.reduce(0, fn {_key, entry}, sum ->
      entry.definition.hit_bonuses
      |> Enum.filter(
        &(&1.applies_to == :all_hits or
            (&1.applies_to == :shiv_token and kind == :shiv_token))
      )
      |> Enum.reduce(sum, fn bonus, current ->
        bound =
          bonus
          |> HitBonus.bind_targets(%{self: owner})
          |> HitBonus.bind_context(%{power_stacks: entry.stacks})

        current + HitBonus.evaluate(bound, state)
      end)
    end)
  end
end
