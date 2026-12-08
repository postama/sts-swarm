defmodule Spire.CardMove do
  @moduledoc "Shared physical-card movement, retention cleanup, and movement-derived events."
  alias Spire.{CardAbilities, CardRef, Catalog, Event, Quantity, Reactions, State, Target, Zones}
  @zones [:hand, :draw, :discard, :exhaust, :playing, :powers, :scry, :supply, :attached]
  @reasons [:effect, :manual_discard, :end_turn, :ethereal, :cleanup, :scry, :expiry]
  @enforce_keys [:owner, :card, :from, :to, :reason]
  defstruct [:owner, :card, :from, :to, :reason]
  @type t :: %__MODULE__{}
  def zones, do: @zones
  def reasons, do: @reasons

  def new(owner, card, from, to, reason \\ :effect) do
    unless Target.valid?(owner) and CardRef.valid?(card) and from in @zones and to in @zones and
             reason in @reasons and
             (from != to or from in [:draw, :discard]) and
             (reason != :manual_discard or {from, to} == {:hand, :discard}) and
             (reason != :end_turn or {from, to} == {:hand, :discard}) and
             (reason != :ethereal or {from, to} == {:hand, :exhaust}) and
             (reason != :scry or (from in [:draw, :scry] and to == :discard)) and
             (reason != :expiry or {from, to} == {:powers, :exhaust}) and
             (reason != :cleanup or
                (from == :playing and to in [:draw, :discard, :exhaust, :powers, :attached])) do
      raise ArgumentError, "invalid card movement"
    end

    %__MODULE__{owner: owner, card: card, from: from, to: to, reason: reason}
  end

  def bind_targets(%__MODULE__{} = move, bindings),
    do: %{
      move
      | owner: Target.bind(move.owner, bindings),
        card: CardRef.bind(move.card, bindings)
    }

  def mechanics(%__MODULE__{} = move),
    do: %{
      op: :move_card,
      owner: Target.mechanics(move.owner),
      card: CardRef.mechanics(move.card),
      from: move.from,
      to: move.to,
      reason: move.reason
    }

  def uncertain?(state, %__MODULE__{from: :draw} = move),
    do:
      move.card not in State.zones!(state, move.owner).known_top and
        move.card not in State.zones!(state, move.owner).known_draw

  def uncertain?(_state, %__MODULE__{}), do: false

  def resolve(state, move, options \\ []) do
    {state, result, events} = transition(state, move, options)

    events =
      if move.reason == :manual_discard,
        do: events ++ [Event.new(:discard_action, move.owner, Quantity.literal(:count, 1))],
        else: events

    state = state |> Reactions.record_window(events) |> retire_returned_copy(result)
    {state, result}
  end

  @doc "Moves a homogeneous public batch or draw-pile Exhaust before recording one event window."
  def resolve_batch(state, moves, options \\ [])
  def resolve_batch(state, [], _options), do: {state, []}

  def resolve_batch(%State{} = state, [%__MODULE__{} = first | _] = moves, options) do
    unless ((first.from in [:hand, :discard, :exhaust] and first.to in [:discard, :exhaust]) or
              {first.from, first.to, first.reason} == {:draw, :exhaust, :effect}) and
             Enum.all?(moves, fn
               %__MODULE__{} = move ->
                 {move.owner, move.from, move.to, move.reason} ==
                   {first.owner, first.from, first.to, first.reason}

               _ ->
                 false
             end) and length(Enum.uniq_by(moves, & &1.card)) == length(moves),
           do:
             raise(
               ArgumentError,
               "batch movement requires distinct copies with one public-zone transfer rule"
             )

    {state, trace, events} =
      Enum.reduce(moves, {state, [], []}, fn move, {state, trace, events} ->
        {state, result, facts} = transition(state, move, options)
        {state, trace ++ [result], events ++ facts}
      end)

    events =
      if first.reason == :manual_discard,
        do: events ++ [Event.new(:discard_action, first.owner, Quantity.literal(:count, 1))],
        else: events

    state =
      Enum.reduce(trace, Reactions.record_window(state, events), &retire_returned_copy(&2, &1))

    {state, trace}
  end

  defp retire_returned_copy(state, %{destination: :supply, owner: owner, card: copy}),
    do: CardAbilities.retire(state, owner, copy)

  defp retire_returned_copy(state, _result), do: state

  @doc "Authoritative transition without dispatch, so cleanup can join one larger event window."
  def transition(%State{} = state, %__MODULE__{} = move, options \\ []) do
    before = State.zones!(state, move.owner)

    destination =
      if move.to == :exhaust do
        case Keyword.get(options, :catalog) do
          %Catalog{} = catalog -> Catalog.card!(catalog, state, move.card).exhaust_destination
          nil -> Keyword.get(options, :exhaust_destination, :exhaust)
        end
      else
        move.to
      end

    unless destination in @zones and (move.to != :exhaust or destination in [:exhaust, :supply]),
      do: raise(ArgumentError, "invalid physical destination")

    unless move.card in Map.fetch!(before, move.from),
      do: raise(ArgumentError, "card is not in the source zone")

    zones =
      if move.from == :hand,
        do: Zones.remove_hand(before, move.card),
        else: Map.update!(before, move.from, &List.delete(&1, move.card))

    zones = Map.update!(zones, destination, &(&1 ++ [move.card]))

    known =
      if move.from == :draw, do: List.delete(before.known_top, move.card), else: before.known_top

    contents =
      if move.from == :draw,
        do: List.delete(before.known_draw, move.card),
        else: before.known_draw

    contents =
      if destination == :draw, do: Enum.sort(Enum.uniq([move.card | contents])), else: contents

    zones = %{
      zones
      | known_top: if(destination == :draw, do: [move.card | known], else: known),
        known_draw: contents
    }

    state = State.put_zones(state, move.owner, zones)

    result =
      Map.merge(mechanics(move), %{
        destination: destination,
        before: Zones.observe(before),
        after: Zones.observe(zones),
        retention_cleared: move.from == :hand and move.card in before.retained
      })

    events =
      [Event.new(:card_moved, move.owner, Quantity.literal(:count, 1), move.card)] ++
        if(move.to == :exhaust and move.from != :exhaust,
          do: [Event.new(:card_exhausted, move.owner, Quantity.literal(:count, 1), move.card)],
          else: []
        ) ++
        if(move.to == :discard and move.from != :discard and move.reason != :cleanup,
          do: [Event.new(:card_discarded, move.owner, Quantity.literal(:count, 1), move.card)],
          else: []
        ) ++
        if(move.reason == :manual_discard,
          do: [
            Event.new(:manual_card_discarded, move.owner, Quantity.literal(:count, 1), move.card)
          ],
          else: []
        ) ++
        if(move.reason == :scry,
          do: [Event.new(:scry_discarded, move.owner, Quantity.literal(:count, 1), move.card)],
          else: []
        )

    {state, result, events}
  end
end
