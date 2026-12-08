defmodule Spire.CardHistory do
  @moduledoc "Immutable definitions recorded in card-body play order for the current turn."
  alias Spire.{Card, CardCost, CardFilter, CardMove, Catalog, Quantity, State, CardRef, Target}

  @enforce_keys [:owner, :card]
  defstruct [:owner, :card]
  @type t :: %__MODULE__{}

  def body_start(owner, card) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid history body entry")

    %__MODULE__{owner: owner, card: card}
  end

  def bind_targets(rule, bindings),
    do: body_start(Target.bind(rule.owner, bindings), CardRef.bind(rule.card, bindings))

  def mechanics(rule),
    do: %{
      op: :record_card_body_start,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card)
    }

  def enter(state, rule) do
    snapshot = Map.fetch!(state.card_play_snapshots, rule.card)

    unless snapshot.owner == rule.owner and not snapshot.entered,
      do: raise(ArgumentError, "card body already entered or owner mismatch")

    state =
      record(state, rule.owner, rule.card, snapshot.card, snapshot.x_energy, snapshot.fixed_zero)

    state = put_in(state.card_play_snapshots[rule.card].entered, true)
    Spire.AttackPlay.enter(state, rule.owner, rule.card, snapshot.card.kind)
  end

  def fetch!(state, id),
    do:
      Enum.find(state.card_history, &(&1.id == id)) ||
        raise(ArgumentError, "unknown card history entry")

  def last_match(state, owner, cost, catalog \\ nil) when is_integer(cost) and cost >= 0 do
    unless State.actor!(state, owner).role == :player,
      do: raise(ArgumentError, "history copier must be a player")

    state.card_history
    |> Enum.reverse()
    |> Enum.find(fn entry ->
      CardFilter.evaluate(CardFilter.history_copy_eligible(), entry.card) and
        current_cost(state, owner, entry, catalog) == cost
    end)
  end

  @doc "A copied definition's own cost rules use the copying player, with no retained-card memory."
  def current_cost(state, owner, %{card: card} = entry, catalog) do
    cost =
      card.cost
      |> CardCost.bind_targets(%{
        self: owner,
        source_card: entry.source || "@nonphysical-history"
      })
      |> CardCost.bind_play(%{x_energy: 0, retained_last_turn: 0, manual_play: 0})
      |> CardCost.effective(state, owner, card)

    case cost do
      %CardCost{} -> :x
      %Quantity{} -> Quantity.evaluate(cost, state, catalog)
    end
  end

  def start(state, owner, copy, %Card{} = card, x_energy \\ 0, fixed_zero \\ false) do
    unless State.actor!(state, owner).role == :player and
             not Map.has_key?(state.card_play_snapshots, copy) and is_integer(x_energy) and
             x_energy >= 0 and is_boolean(fixed_zero),
           do: raise(ArgumentError, "card play already active or invalid owner")

    %{
      state
      | card_play_snapshots:
          Map.put(state.card_play_snapshots, copy, %{
            owner: owner,
            card: card,
            x_energy: x_energy,
            fixed_zero: fixed_zero,
            entered: false
          })
    }
  end

  def complete(state, owner, copy) do
    case Map.pop(state.card_play_snapshots, copy) do
      {nil, _} ->
        state

      {%{owner: ^owner, entered: entered}, rest} ->
        state = %{state | card_play_snapshots: rest}
        if entered, do: Spire.AttackPlay.leave(state, owner, copy), else: state

      _ ->
        raise ArgumentError, "card history owner mismatch"
    end
  end

  @doc "Records a played definition, including future nonphysical history sources."
  def record(state, owner, source, %Card{} = card, x_energy \\ 0, fixed_zero \\ false) do
    unless State.actor!(state, owner).role == :player and (is_nil(source) or is_binary(source)),
      do: raise(ArgumentError, "invalid history source")

    _ = Catalog.validate_card!(card)

    unless is_integer(x_energy) and x_energy >= 0 and is_boolean(fixed_zero),
      do: raise(ArgumentError, "history X must be nonnegative Energy")

    entry = %{
      id: state.next_card_history,
      owner: owner,
      source: source,
      card: card,
      x_energy: x_energy,
      fixed_zero: fixed_zero
    }

    %{
      state
      | card_history: state.card_history ++ [entry],
        next_card_history: state.next_card_history + 1
    }
  end

  def observe(state),
    do:
      Enum.map(state.card_history, fn entry ->
        %{
          id: entry.id,
          owner: entry.owner,
          source: entry.source,
          fixed_zero: entry.fixed_zero,
          x_energy: Quantity.mechanics(Quantity.literal(:energy, entry.x_energy)),
          card: Card.mechanics(entry.card)
        }
      end)

  def validate_state!(state) do
    unless is_map(state.card_play_snapshots) and is_list(state.card_history) and
             is_integer(state.next_card_history) and state.next_card_history > 0,
           do: raise(ArgumentError, "invalid card history storage")

    for {copy, snapshot} <- state.card_play_snapshots do
      unless is_binary(copy) and is_map(snapshot) and
               Enum.sort(Map.keys(snapshot)) == [:card, :entered, :fixed_zero, :owner, :x_energy] and
               is_boolean(snapshot.entered) and is_boolean(snapshot.fixed_zero) and
               is_integer(snapshot.x_energy) and
               snapshot.x_energy >= 0 and
               State.actor!(state, snapshot.owner).role == :player and
               Enum.any?(
                 CardMove.zones(),
                 &(copy in Map.fetch!(State.zones!(state, snapshot.owner), &1))
               ),
             do: raise(ArgumentError, "active play snapshot needs its owned physical copy")

      _ = Catalog.validate_card!(snapshot.card)
    end

    ids =
      Enum.map(state.card_history, fn entry ->
        unless is_map(entry) and
                 Enum.sort(Map.keys(entry)) == [
                   :card,
                   :fixed_zero,
                   :id,
                   :owner,
                   :source,
                   :x_energy
                 ] and
                 is_boolean(entry.fixed_zero) and is_integer(entry.x_energy) and
                 entry.x_energy >= 0 and
                 is_integer(entry.id) and entry.id > 0 and entry.id < state.next_card_history and
                 State.actor!(state, entry.owner).role == :player and
                 (is_nil(entry.source) or is_binary(entry.source)),
               do: raise(ArgumentError, "invalid completed card history entry")

        _ = Catalog.validate_card!(entry.card)
        entry.id
      end)

    unless ids == Enum.sort(Enum.uniq(ids)),
      do: raise(ArgumentError, "history IDs must increase in play order")

    state
  end
end
