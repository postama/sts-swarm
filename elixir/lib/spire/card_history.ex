defmodule Spire.CardHistory do
  @moduledoc "Immutable play-start definitions recorded in global completion order for the current turn."
  alias Spire.{Card, CardMove, Catalog, State}

  def start(state, owner, copy, %Card{} = card) do
    unless State.actor!(state, owner).role == :player and
             not Map.has_key?(state.card_play_snapshots, copy),
           do: raise(ArgumentError, "card play already active or invalid owner")

    %{
      state
      | card_play_snapshots: Map.put(state.card_play_snapshots, copy, %{owner: owner, card: card})
    }
  end

  def complete(state, owner, copy) do
    case Map.pop(state.card_play_snapshots, copy) do
      {nil, _} ->
        state

      {%{owner: ^owner, card: card}, rest} ->
        record(%{state | card_play_snapshots: rest}, owner, copy, card)

      _ ->
        raise ArgumentError, "card history owner mismatch"
    end
  end

  @doc "Records a completed definition, including future nonphysical history sources."
  def record(state, owner, source, %Card{} = card) do
    unless State.actor!(state, owner).role == :player and (is_nil(source) or is_binary(source)),
      do: raise(ArgumentError, "invalid history source")

    _ = Catalog.validate_card!(card)
    entry = %{id: state.next_card_history, owner: owner, source: source, card: card}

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
          card: Card.mechanics(entry.card)
        }
      end)

  def validate_state!(state) do
    unless is_map(state.card_play_snapshots) and is_list(state.card_history) and
             is_integer(state.next_card_history) and state.next_card_history > 0,
           do: raise(ArgumentError, "invalid card history storage")

    for {copy, snapshot} <- state.card_play_snapshots do
      unless is_binary(copy) and is_map(snapshot) and
               Enum.sort(Map.keys(snapshot)) == [:card, :owner] and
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
        unless is_map(entry) and Enum.sort(Map.keys(entry)) == [:card, :id, :owner, :source] and
                 is_integer(entry.id) and entry.id > 0 and entry.id < state.next_card_history and
                 State.actor!(state, entry.owner).role == :player and
                 (is_nil(entry.source) or is_binary(entry.source)),
               do: raise(ArgumentError, "invalid completed card history entry")

        _ = Catalog.validate_card!(entry.card)
        entry.id
      end)

    unless ids == Enum.sort(Enum.uniq(ids)),
      do: raise(ArgumentError, "history IDs must increase in completion order")

    state
  end
end
