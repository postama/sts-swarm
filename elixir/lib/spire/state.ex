defmodule Spire.State do
  @moduledoc "Immutable core combat state with explicit resources, card zones, and reaction windows."
  alias Spire.{Actor, Die, DieControl, EnemyLayout, RNG, Zones, ReactionState, Reactions}
  @enforce_keys [:actors, :rng]
  defstruct [
    :actors,
    :rng,
    enemy_layout: %EnemyLayout{},
    enemy_intents: %{},
    enemy_die_intents: %{},
    summons: %{},
    summon_pools: %{},
    next_summon: 1,
    death_arrivals: %{},
    enemy_jumps: %{},
    regrowing: %{},
    escaped: [],
    card_instances: %{},
    card_copies: %{},
    card_play_snapshots: %{},
    play_stack: [],
    card_history: [],
    card_attachments: %{},
    hp_loss_guards: %{},
    next_card_attachment: 1,
    next_card_history: 1,
    next_card_instance: 1,
    stances: %{},
    shivs: %{},
    poison: %{},
    zones: %{},
    reactions: %ReactionState{},
    die: %Die{},
    die_controls: %{},
    die_control_uses: %{},
    powers: %{},
    potions: %{},
    potion_deck: nil,
    potion_offers: %{},
    run_item_request: nil,
    pending_choice: nil,
    reaction_continuations: [],
    turn_stats: %{},
    combat_stats: %{}
  ]

  @type t :: %__MODULE__{actors: %{String.t() => Actor.t()}, rng: RNG.t()}

  def new(actors, seed \\ 0) when is_map(actors) do
    actors =
      Map.new(actors, fn {id, actor} ->
        unless is_binary(id), do: raise(ArgumentError, "actor IDs must be strings")
        {id, Actor.validate!(actor)}
      end)

    stances = for {id, actor} <- actors, actor.role == :player, into: %{}, do: {id, :neutral}

    %__MODULE__{
      actors: actors,
      rng: RNG.new(seed),
      stances: stances,
      shivs: Map.new(stances, fn {owner, _} -> {owner, 0} end),
      enemy_layout: EnemyLayout.new(actors)
    }
  end

  def stance!(state, owner) do
    unless actor!(state, owner).role == :player,
      do: raise(ArgumentError, "only players have stances")

    Map.fetch!(state.stances, owner)
  end

  def put_stance(state, owner, stance) do
    _ = stance!(state, owner)
    unless stance in Spire.Stance.values(), do: raise(ArgumentError, "unknown stance")
    %{state | stances: Map.put(state.stances, owner, stance)}
  end

  def actor!(%__MODULE__{actors: actors}, id), do: Map.fetch!(actors, id)

  def put_actor(%__MODULE__{} = state, id, actor) do
    _ = Map.fetch!(state.actors, id)
    state = %{state | actors: Map.put(state.actors, id, Actor.validate!(actor))}

    if actor.role == :enemy and actor.hp == 0,
      do: Spire.Poison.clear_defeated(state, id),
      else: state
  end

  def zones!(%__MODULE__{zones: zones}, id), do: Map.fetch!(zones, id)

  def outcome(%__MODULE__{actors: actors, death_arrivals: arrivals}) do
    cond do
      Enum.any?(actors, fn {_id, actor} -> actor.role == :player and actor.hp == 0 end) ->
        :lost

      map_size(arrivals) == 0 and
          not Enum.any?(actors, fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end) ->
        :won

      true ->
        :ongoing
    end
  end

  def put_zones(%__MODULE__{} = state, id, %Zones{} = zones) do
    _ = actor!(state, id)
    zones = Zones.validate!(zones)
    state = %{state | zones: Map.put(state.zones, id, zones)}
    Spire.HpLossGuard.prune(state, id, zones)
  end

  @doc "Public state for simulator diagnostics. Use ModelObservation for structured model input."
  def observe(%__MODULE__{actors: actors, zones: zones, die: die} = state) do
    %{
      actors: Map.new(actors, fn {id, actor} -> {id, Map.from_struct(actor)} end),
      enemy_layout: EnemyLayout.observe(state),
      escaped: state.escaped,
      summons: Map.new(state.summons, fn {id, summon} -> {id, %{owner: summon.owner}} end),
      death_arrivals: Enum.sort(Map.keys(state.death_arrivals)),
      regrowing: state |> Spire.EnemyRegrowth.eligible() |> Enum.map(&elem(&1, 0)) |> Enum.sort(),
      card_copies: state.card_copies,
      card_history: Spire.CardHistory.observe(state),
      play_stack: state.play_stack,
      card_attachments: Spire.CardAttachment.observe(state),
      hp_loss_guards: state.hp_loss_guards,
      enemy_intents:
        Map.new(state.enemy_intents, fn {id, rule} -> {id, Spire.Program.mechanics(rule)} end),
      stances:
        Map.new(state.stances, fn {id, stance} -> {id, Spire.Stance.mechanics(stance)} end),
      shivs: state.shivs,
      orb_rules: Spire.Orbs.observe(state),
      miracle_rules: Spire.Miracles.rules(),
      poison: state.poison,
      poison_rules: Spire.Poison.rules(),
      zones: Map.new(zones, fn {id, piles} -> {id, Zones.observe(piles)} end),
      reactions: Reactions.observe_public(state),
      die: Die.observe(die),
      die_controls:
        Map.new(state.die_controls, fn {id, control} -> {id, DieControl.mechanics(control)} end),
      die_control_uses: state.die_control_uses,
      powers:
        Map.new(state.powers, fn {owner, powers} ->
          {owner,
           Map.new(powers, fn {key, entry} ->
             value = %{definition: Spire.Power.mechanics(entry.definition), stacks: entry.stacks}

             value =
               if entry.definition.active,
                 do:
                   Map.put(
                     value,
                     :active_uses_remaining,
                     Spire.ActivePower.remaining(state, owner, key)
                   ),
                 else: value

             {key, value}
           end)}
        end),
      potions: Spire.PotionInventory.observe(state),
      run_item_request:
        if(state.run_item_request, do: Spire.RunItemHandoff.mechanics(state.run_item_request)),
      potion_deck_count: length(state.potion_deck || []),
      potion_offers:
        Map.new(state.potion_offers, fn {owner, offers} ->
          {owner, Enum.map(offers, &Spire.Potion.mechanics/1)}
        end),
      pending_choice: Spire.Choices.observe(state.pending_choice),
      reaction_continuations:
        Enum.map(state.reaction_continuations, &Spire.Program.mechanics(&1.body)),
      turn_stats: Spire.TurnStats.observe(state),
      combat_stats: Spire.CombatStats.observe(state)
    }
  end
end
