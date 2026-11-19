defmodule Spire.CardPlay do
  @moduledoc "Base card-play lifecycle; full turn/phase scheduling is owned by the combat engine."
  alias Spire.{Action, Catalog, Effect, Event, Program, Quantity, Reactions, Resolver, State}

  def legal_actions(%State{} = state, %Catalog{} = catalog, player) do
    actor = State.actor!(state, player)
    if actor.role != :player, do: raise(ArgumentError, "card owner must be a player")

    if state.reactions.pending != [] or State.outcome(state) != :ongoing do
      []
    else
      for copy <- State.zones!(state, player).hand,
          card = Catalog.card!(catalog, copy),
          card.playable,
          target <- targets(state, card.target),
          bindings = bindings(player, target),
          cost = Quantity.evaluate(Quantity.bind_targets(card.cost, bindings), state),
          cost <= actor.energy do
        Action.play_card(copy, target)
      end
    end
  end

  def play(%State{} = state, %Catalog{} = catalog, player, %Action{} = action) do
    {state, card, body, trace} = prepare!(state, catalog, player, action)
    {state, body_trace} = Program.run(state, body, combat: true)
    {state, cleanup} = finish(state, player, action.copy, card)
    {state, trace ++ body_trace ++ [cleanup]}
  end

  def preview(%State{} = state, %Catalog{} = catalog, player, %Action{} = action) do
    case preview_transition(state, catalog, player, action) do
      {state, trace} ->
        %{observation: State.observe(state), trace: trace}

      {:chance, state, trace, effect} ->
        %{
          status: :requires_chance,
          observation: State.observe(state),
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  @doc false
  def preview_transition(%State{} = state, %Catalog{} = catalog, player, %Action{} = action) do
    {state, card, body, trace} = prepare!(state, catalog, player, action)

    case Program.preview_transition(state, body, combat: true) do
      {state, body_trace} ->
        {state, cleanup} = finish(state, player, action.copy, card)
        {state, trace ++ body_trace ++ [cleanup]}

      {:chance, state, body_trace, effect} ->
        {:chance, state, trace ++ body_trace, effect}
    end
  end

  defp prepare!(state, catalog, player, action) do
    unless action in legal_actions(state, catalog, player),
      do: raise(ArgumentError, "illegal card play")

    card = Catalog.card!(catalog, action.copy)
    bindings = bindings(player, action.target)
    cost = Quantity.bind_targets(card.cost, bindings)
    {state, payment} = Resolver.resolve(state, Effect.spend_energy(player, cost))
    zones = State.zones!(state, player)

    state =
      State.put_zones(state, player, %{
        zones
        | hand: List.delete(zones.hand, action.copy),
          playing: zones.playing ++ [action.copy]
      })

    {state, card, Program.bind_targets(card.body, bindings),
     [payment, %{op: :card_started, card: action.copy}]}
  end

  defp finish(state, player, copy, card) do
    zones = State.zones!(state, player)
    destination = Map.fetch!(zones, card.destination) ++ [copy]

    zones =
      zones
      |> Map.put(:playing, List.delete(zones.playing, copy))
      |> Map.put(card.destination, destination)

    state = State.put_zones(state, player, zones)

    events =
      if card.destination == :exhaust,
        do: [Event.new(:card_exhausted, player, Quantity.literal(:count, 1), copy)],
        else: []

    kind_event =
      case card.kind do
        :attack -> [:attack_played]
        :skill -> [:skill_played]
        :power -> [:power_played]
        _ -> []
      end

    events =
      events ++
        Enum.map(
          [:card_played | kind_event],
          &Event.new(&1, player, Quantity.literal(:count, 1), copy)
        )

    state = Reactions.record_window(state, events)
    {state, %{op: :card_cleanup, card: copy, destination: card.destination}}
  end

  defp targets(_state, :none), do: [nil]

  defp targets(state, :enemy) do
    state.actors
    |> Enum.filter(fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  defp bindings(player, nil), do: %{self: player}
  defp bindings(player, target), do: %{self: player, target: target}
end
