defmodule Spire.Actor do
  @moduledoc "Resource-bearing combat participant; identity belongs to State, not mechanics."
  @player_block_cap 20
  @energy_cap 6
  @miracle_cap 5
  @gold_cap 70

  @enforce_keys [:role, :hp, :max_hp]
  defstruct [
    :role,
    :hp,
    :max_hp,
    enemy_traits: [],
    block: 0,
    energy: 0,
    gold: 0,
    strength: 0,
    weak: 0,
    vulnerable: 0,
    miracles: 0,
    orb_board: nil,
    orb_slots: 0,
    orbs: [],
    hp_lost_this_turn: 0,
    hp_loss_cap_remaining: nil
  ]

  @type t :: %__MODULE__{
          role: :player | :enemy,
          hp: non_neg_integer(),
          max_hp: pos_integer(),
          enemy_traits: [:guarded_ally],
          block: non_neg_integer(),
          energy: non_neg_integer(),
          gold: non_neg_integer(),
          strength: non_neg_integer(),
          weak: non_neg_integer(),
          miracles: non_neg_integer(),
          orb_board: :defect | :prismatic | nil,
          orb_slots: non_neg_integer(),
          orbs: [:lightning | :frost | :dark],
          hp_lost_this_turn: non_neg_integer(),
          hp_loss_cap_remaining: non_neg_integer() | nil,
          vulnerable: non_neg_integer()
        }

  def player_block_cap, do: @player_block_cap
  def energy_cap, do: @energy_cap
  def miracle_cap, do: @miracle_cap
  def gold_cap, do: @gold_cap

  @doc "Static ceilings in the same units as the corresponding live resources."
  def resource_caps(actor) do
    Map.merge(Spire.Status.caps(), %{
      hp: actor.max_hp,
      block: if(actor.role == :player, do: @player_block_cap),
      energy: @energy_cap,
      gold: if(actor.role == :player, do: @gold_cap),
      miracles: if(actor.role == :player, do: @miracle_cap),
      orbs: if(actor.role == :player, do: actor.orb_slots)
    })
  end

  def enemy_traits, do: [:guarded_ally]

  def new(role, hp, max_hp, options \\ []) do
    slots =
      case Keyword.get(options, :orb_board) do
        :defect -> 3
        :prismatic -> 2
        _ -> 0
      end

    options = Keyword.put_new(options, :orb_slots, slots)
    actor = struct!(__MODULE__, Keyword.merge(options, role: role, hp: hp, max_hp: max_hp))
    validate!(actor)
  end

  @doc "Consumes the player's current loss budget before recording actual HP changes. Healing never refunds it."
  def lose_hp(%__MODULE__{} = actor, amount) when is_integer(amount) and amount >= 0 do
    lost = min(actor.hp, amount)

    lost =
      if is_nil(actor.hp_loss_cap_remaining),
        do: lost,
        else: min(lost, actor.hp_loss_cap_remaining)

    next = %{actor | hp: actor.hp - lost}

    next =
      if actor.role == :player do
        %{
          next
          | hp_lost_this_turn: actor.hp_lost_this_turn + lost,
            hp_loss_cap_remaining:
              if(is_nil(actor.hp_loss_cap_remaining),
                do: nil,
                else: actor.hp_loss_cap_remaining - lost
              )
        }
      else
        next
      end

    {next, lost}
  end

  @doc "A newly defeated enemy loses combat tokens; report cleanup separately from damage absorption."
  def finish_hp_change(
        %__MODULE__{role: :enemy, hp: old},
        %__MODULE__{role: :enemy, hp: 0} = actor
      )
      when old > 0 do
    cleared = Map.take(Map.from_struct(actor), [:block, :strength, :weak, :vulnerable])
    {%{actor | block: 0, strength: 0, weak: 0, vulnerable: 0}, cleared}
  end

  def finish_hp_change(%__MODULE__{}, %__MODULE__{} = actor),
    do: {actor, %{block: 0, strength: 0, weak: 0, vulnerable: 0}}

  def validate!(%__MODULE__{} = actor) do
    unless actor.role in [:player, :enemy] and is_integer(actor.max_hp) and actor.max_hp > 0 and
             is_list(actor.enemy_traits) and
             actor.enemy_traits == Enum.sort(Enum.uniq(actor.enemy_traits)) and
             Enum.all?(actor.enemy_traits, &(&1 in enemy_traits())) and
             (actor.role == :enemy or actor.enemy_traits == []) and
             is_integer(actor.hp) and actor.hp >= 0 and actor.hp <= actor.max_hp and
             is_integer(actor.block) and actor.block >= 0 and
             (actor.role != :player or actor.block <= @player_block_cap) and
             is_integer(actor.energy) and actor.energy in 0..@energy_cap and
             is_integer(actor.gold) and actor.gold in 0..@gold_cap and
             (actor.role == :player or actor.gold == 0) and
             is_integer(actor.strength) and actor.strength in 0..Spire.Status.cap(:strength) and
             is_integer(actor.weak) and actor.weak in 0..Spire.Status.cap(:weak) and
             is_integer(actor.vulnerable) and actor.vulnerable in 0..Spire.Status.cap(:vulnerable) and
             is_integer(actor.miracles) and actor.miracles in 0..@miracle_cap and
             actor.orb_board in [nil, :defect, :prismatic] and
             is_integer(actor.orb_slots) and actor.orb_slots >= 0 and
             is_list(actor.orbs) and length(actor.orbs) <= actor.orb_slots and
             Enum.all?(actor.orbs, &(&1 in [:lightning, :frost, :dark])) and
             is_integer(actor.hp_lost_this_turn) and actor.hp_lost_this_turn >= 0 and
             (is_nil(actor.hp_loss_cap_remaining) or
                (is_integer(actor.hp_loss_cap_remaining) and actor.hp_loss_cap_remaining >= 0)) and
             (actor.role == :player or
                (actor.miracles == 0 and is_nil(actor.orb_board) and actor.orb_slots == 0 and
                   actor.hp_lost_this_turn == 0 and
                   is_nil(actor.hp_loss_cap_remaining))) do
      raise ArgumentError, "invalid actor resources"
    end

    %{actor | orbs: Enum.sort(actor.orbs)}
  end
end
