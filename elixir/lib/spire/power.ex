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

    unless Enum.all?(
             Keyword.keys(options),
             &(&1 in [
                 :max_stacks,
                 :hit_bonuses,
                 :blocks_card_play,
                 :expires_after_end_turn,
                 :replace_stacks_on_apply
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
      |> Enum.any?(& &1.definition.blocks_card_play)

  @doc "Captures all live owner-bound passive bonuses without changing state or consulting content IDs."
  def hit_bonus(state, owner) do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.reduce(0, fn {_key, entry}, sum ->
      Enum.reduce(entry.definition.hit_bonuses, sum, fn bonus, current ->
        bound =
          bonus
          |> HitBonus.bind_targets(%{self: owner})
          |> HitBonus.bind_context(%{power_stacks: entry.stacks})

        current + HitBonus.evaluate(bound, state)
      end)
    end)
  end
end
