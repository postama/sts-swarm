defmodule Spire.CardCopy do
  @moduledoc "Free, non-copyable Attack/Skill instances with separate play facts and transient cleanup."
  alias Spire.{
    Card,
    CardHistory,
    CardAbilities,
    CardFilter,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    ChooseEnemy,
    Power,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  @enforce_keys [:op, :owner]
  defstruct [
    :op,
    :owner,
    :source,
    :target,
    :copy,
    :kind,
    :x_energy,
    :retained_last_turn,
    :eligibility,
    :history
  ]

  @type t :: %__MODULE__{}

  def new(owner, source, options \\ []) do
    unless Keyword.keys(options) -- [:target, :x_energy, :retained_last_turn, :eligibility] == [],
      do: raise(ArgumentError, "invalid card copy options")

    options =
      Keyword.merge(
        [
          x_energy: Quantity.literal(:energy, 0),
          retained_last_turn: Quantity.literal(:count, 0),
          eligibility: CardFilter.replay_eligible()
        ],
        options
      )

    rule =
      struct!(
        __MODULE__,
        Keyword.merge(options, op: :play_card_copy, owner: owner, source: source)
      )

    unless Target.valid?(owner) and CardRef.valid?(source) and
             (is_nil(rule.target) or Target.valid?(rule.target)) and
             match?(%Quantity{unit: :energy}, rule.x_energy) and
             match?(%Quantity{unit: :count}, rule.retained_last_turn) and
             is_struct(rule.eligibility, CardFilter),
           do: raise(ArgumentError, "invalid card copy")

    rule
  end

  def finish(owner, copy, kind) do
    unless Target.valid?(owner) and CardRef.valid?(copy) and kind in [:attack, :skill],
      do: raise(ArgumentError, "invalid card copy finish")

    %__MODULE__{op: :finish_card_copy, owner: owner, copy: copy, kind: kind}
  end

  def history(owner, id, options \\ []) when is_integer(id) and id > 0 do
    rule =
      new(
        owner,
        "@history",
        Keyword.put_new(options, :eligibility, CardFilter.history_copy_eligible())
      )

    %{rule | op: :play_history_card_copy, source: nil, history: id}
  end

  def bind_targets(%{op: :play_history_card_copy} = rule, bindings),
    do:
      history(Target.bind(rule.owner, bindings), rule.history,
        target: if(rule.target, do: Target.bind(rule.target, bindings), else: nil),
        x_energy: Quantity.bind_targets(rule.x_energy, bindings),
        retained_last_turn: Quantity.bind_targets(rule.retained_last_turn, bindings),
        eligibility: rule.eligibility
      )

  def bind_targets(%{op: :finish_card_copy} = rule, bindings),
    do: finish(Target.bind(rule.owner, bindings), CardRef.bind(rule.copy, bindings), rule.kind)

  def bind_targets(rule, bindings),
    do:
      new(Target.bind(rule.owner, bindings), CardRef.bind(rule.source, bindings),
        target: if(rule.target, do: Target.bind(rule.target, bindings), else: nil),
        x_energy: Quantity.bind_targets(rule.x_energy, bindings),
        retained_last_turn: Quantity.bind_targets(rule.retained_last_turn, bindings),
        eligibility: rule.eligibility
      )

  def bind(%{op: :finish_card_copy} = rule, _amount), do: rule

  def bind(rule, amount),
    do: %{
      rule
      | x_energy: Quantity.bind(rule.x_energy, amount),
        retained_last_turn: Quantity.bind(rule.retained_last_turn, amount)
    }

  def bind_context(%{op: :finish_card_copy} = rule, _context), do: rule

  def bind_context(rule, context),
    do: %{
      rule
      | x_energy: Quantity.bind_context(rule.x_energy, context),
        retained_last_turn: Quantity.bind_context(rule.retained_last_turn, context)
    }

  def mechanics(%{op: :finish_card_copy} = rule),
    do: %{
      op: :finish_card_copy,
      owner: Target.mechanics(rule.owner),
      copy: CardRef.mechanics(rule.copy),
      kind: rule.kind
    }

  def mechanics(%{op: :play_history_card_copy} = rule) do
    normal = mechanics(%{rule | op: :play_card_copy, source: "@history"})

    normal
    |> Map.delete(:source)
    |> Map.put(:op, :play_history_card_copy)
    |> Map.put(:history_id, rule.history)
  end

  def mechanics(rule),
    do: %{
      op: :play_card_copy,
      owner: Target.mechanics(rule.owner),
      source: CardRef.mechanics(rule.source),
      target: if(rule.target, do: Target.mechanics(rule.target), else: nil),
      x_energy: Quantity.mechanics(rule.x_energy),
      retained_last_turn: Quantity.mechanics(rule.retained_last_turn),
      eligibility: CardFilter.mechanics(rule.eligibility),
      energy_cost: :free,
      cleanup: :vanish,
      copies_cannot_be_copied: true
    }

  def uncertain?(_state, %{op: :play_history_card_copy}), do: false

  def uncertain?(state, rule) do
    zones = State.zones!(state, rule.owner)

    rule.source in zones.draw and rule.source not in zones.known_top and
      rule.source not in zones.known_draw
  end

  def expand(state, %{op: :play_history_card_copy} = rule, %Catalog{} = catalog) do
    entry = CardHistory.fetch!(state, rule.history)

    unless State.actor!(state, rule.owner).role == :player,
      do: raise(ArgumentError, "history copy owner must be a player")

    expand_card(state, %{rule | source: entry.source}, entry.card, catalog)
  end

  def expand(state, rule, %Catalog{} = catalog) do
    zones = State.zones!(state, rule.owner)

    unless State.actor!(state, rule.owner).role == :player and
             Enum.any?(CardMove.zones(), &(rule.source in Map.fetch!(zones, &1))),
           do: raise(ArgumentError, "copy source must be an owned card")

    card = Catalog.card!(catalog, state, rule.source)
    expand_card(state, rule, card, catalog)
  end

  defp expand_card(state, rule, card, catalog) do
    reason =
      cond do
        State.outcome(state) != :ongoing ->
          :combat_finished

        card.kind not in [:attack, :skill] or not (card.copyable or card.copyable_by_history) or
            not CardFilter.evaluate(rule.eligibility, card) ->
          :ineligible

        not card.playable ->
          :unplayable

        Power.card_play_blocked?(state, rule.owner, card) ->
          :card_play_blocked

        true ->
          nil
      end

    enemies = for {id, actor} <- state.actors, actor.role == :enemy and actor.hp > 0, do: id
    enemies = Enum.sort(enemies)

    cond do
      reason ->
        skip(state, rule, reason)

      card.target == :enemy and is_nil(rule.target) and length(enemies) > 1 ->
        {state,
         ChooseEnemy.new(rule.owner, :enemy, %{rule | target: Target.relative(:chosen_enemy)}),
         [%{op: :copy_target_requested, source: rule.source}]}

      card.target == :enemy and (rule.target || List.first(enemies)) not in enemies ->
        skip(state, rule, :target_unavailable)

      card.target == :none and rule.target != nil ->
        raise ArgumentError, "untargeted copy cannot choose an enemy"

      true ->
        start(
          state,
          rule,
          card,
          catalog,
          if(card.target == :enemy, do: rule.target || hd(enemies), else: nil)
        )
    end
  end

  defp start(state, rule, card, catalog, target) do
    original_state = state
    copied = %{card | copyable: false, copyable_by_history: false}
    {state, copy} = Catalog.instantiate(state, catalog, copied)
    x = Quantity.evaluate(rule.x_energy, state, catalog)
    retained = Quantity.evaluate(rule.retained_last_turn, state, catalog)

    if Card.play_condition_met?(copied, state, catalog, rule.owner, copy, %{
         x_energy: x,
         retained_last_turn: retained
       }) do
      unless retained in [0, 1],
        do: raise(ArgumentError, "retained copy context must be zero or one")

      zones = State.zones!(state, rule.owner)
      state = State.put_zones(state, rule.owner, %{zones | playing: zones.playing ++ [copy]})

      entry = %{owner: rule.owner, source: rule.source}
      entry = if rule.history, do: Map.put(entry, :history, rule.history), else: entry

      state = %{
        state
        | card_copies: Map.put(state.card_copies, copy, entry)
      }

      {state, body, budgets} =
        CardPlay.begin(state, catalog, rule.owner, copy, :playing, target, nil, %{
          x_energy: x,
          retained_last_turn: retained,
          manual_play: 0,
          fixed_zero: original_cost_was_zero?(state, rule, card)
        })

      {state, Program.sequence([body, finish(rule.owner, copy, card.kind)]),
       budgets ++ [%{op: :copy_started, copy: copy, source: rule.source}]}
    else
      skip(original_state, rule, :hand_requirement)
    end
  end

  defp original_cost_was_zero?(state, %{history: history}, _card) when not is_nil(history),
    do: CardHistory.fetch!(state, history).fixed_zero

  defp original_cost_was_zero?(state, rule, card) do
    case Map.fetch(state.card_play_snapshots, rule.source) do
      {:ok, entry} -> entry.fixed_zero
      :error -> match?(%Quantity{unit: :energy, expression: {:literal, 0}}, card.cost)
    end
  end

  defp skip(state, rule, reason),
    do: {state, Program.sequence([]), [%{op: :copy_skipped, source: rule.source, reason: reason}]}

  def complete(state, rule, catalog) do
    entry = Map.fetch!(state.card_copies, rule.copy)
    card = Catalog.card!(catalog, state, rule.copy)

    unless entry.owner == rule.owner and card.kind == rule.kind,
      do: raise(ArgumentError, "invalid copy completion owner or kind")

    zones = State.zones!(state, rule.owner)
    zones = if rule.copy in zones.hand, do: Zones.remove_hand(zones, rule.copy), else: zones

    zones =
      Enum.reduce(CardMove.zones(), zones, fn zone, zones ->
        Map.update!(zones, zone, &List.delete(&1, rule.copy))
      end)

    zones = %{
      zones
      | known_top: List.delete(zones.known_top, rule.copy),
        known_draw: List.delete(zones.known_draw, rule.copy)
    }

    state = State.put_zones(state, rule.owner, zones)
    state = %{state | card_copies: Map.delete(state.card_copies, rule.copy)}
    state = CardPlay.record_completion(state, rule.owner, rule.copy, rule.kind)

    {CardAbilities.sync(state, catalog, rule.owner),
     %{op: :copy_finished, copy: rule.copy, source: entry.source, destination: :vanished}}
  end

  def validate_state!(state) do
    unless is_map(state.card_copies), do: raise(ArgumentError, "invalid active card copies")

    for {copy, entry} <- state.card_copies do
      historical = Map.has_key?(entry, :history)
      keys = if historical, do: [:history, :owner, :source], else: [:owner, :source]

      unless is_binary(copy) and is_map(entry) and Enum.sort(Map.keys(entry)) == keys and
               is_binary(entry.owner) and
               (is_binary(entry.source) or (historical and is_nil(entry.source))) and
               copy != entry.source and
               State.actor!(state, entry.owner).role == :player,
             do: raise(ArgumentError, "invalid active copy relationship")

      card = Map.fetch!(state.card_instances, copy)
      zones = State.zones!(state, entry.owner)

      source_valid =
        if historical do
          historical_entry = CardHistory.fetch!(state, entry.history)
          historical_entry.source == entry.source
        else
          Enum.any?(CardMove.zones(), &(entry.source in Map.fetch!(zones, &1)))
        end

      unless source_valid and
               card.kind in [:attack, :skill] and not card.copyable and
               not card.copyable_by_history and
               Enum.any?(CardMove.zones(), &(copy in Map.fetch!(zones, &1))),
             do: raise(ArgumentError, "active copy has no valid local definition or location")
    end

    state
  end
end
