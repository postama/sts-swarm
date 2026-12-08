defmodule Spire.CardPlay do
  @moduledoc "Base card-play lifecycle; full turn/phase scheduling is owned by the combat engine."
  alias Spire.{
    Action,
    Catalog,
    CardCost,
    CardAbilities,
    CardMove,
    Card,
    Choices,
    Event,
    Program,
    Power,
    PowerChange,
    Quantity,
    Reactions,
    State,
    Zones
  }

  def legal_actions(%State{} = state, %Catalog{} = catalog, player) do
    if play_open?(state, player) do
      Enum.flat_map(
        State.zones!(state, player).hand,
        &actions_for_copy(state, catalog, player, &1)
      )
    else
      []
    end
  end

  @doc false
  def legal_action?(state, catalog, player, %Action{copy: copy} = action) do
    play_open?(state, player) and copy in State.zones!(state, player).hand and
      action in actions_for_copy(state, catalog, player, copy)
  end

  defp play_open?(state, player) do
    actor = State.actor!(state, player)
    if actor.role != :player, do: raise(ArgumentError, "card owner must be a player")

    is_nil(state.pending_choice) and state.reactions.pending == [] and
      state.reaction_continuations == [] and State.outcome(state) == :ongoing
  end

  defp actions_for_copy(state, catalog, player, copy) do
    card = Catalog.card!(catalog, state, copy)

    for target <- playable_targets(state, player, card),
        cost = effective_cost(state, catalog, player, card, copy, target),
        {x_energy, _payment} <- CardCost.choices(cost, state, player),
        Card.play_condition_met?(card, state, catalog, player, copy, %{
          x_energy: x_energy || 0,
          manual_play: 1
        }) do
      Action.play_card(copy, target, x_energy)
    end
  end

  defp effective_cost(state, catalog, player, card, copy, target) do
    card.cost
    |> CardCost.bind_targets(bindings(player, target, copy))
    |> CardCost.bind_play(play_context(state, player, copy))
    |> CardCost.effective(state, player, card, copy)
    |> CardCost.bind_counts(state, catalog)
  end

  def play(%State{} = state, %Catalog{} = catalog, player, %Action{} = action) do
    {state, card, body, trace} = prepare!(state, catalog, player, action)
    {state, body_trace} = Program.run(state, body, combat: true, catalog: catalog)
    {state, cleanup} = complete_or_wait(state, player, action.copy, card)
    {state, trace ++ body_trace ++ [cleanup]}
  end

  def preview(%State{} = state, %Catalog{} = catalog, player, %Action{} = action) do
    case preview_transition(state, catalog, player, action) do
      {state, trace} ->
        Choices.result(state, trace)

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

    case Program.preview_transition(state, body, combat: true, catalog: catalog) do
      {state, body_trace} ->
        {state, cleanup} = complete_or_wait(state, player, action.copy, card)
        {state, trace ++ body_trace ++ [cleanup]}

      {:chance, state, body_trace, effect} ->
        {:chance, state, trace ++ body_trace, effect}
    end
  end

  defp prepare!(state, catalog, player, action) do
    unless legal_action?(state, catalog, player, action),
      do: raise(ArgumentError, "illegal card play")

    card = Catalog.card!(catalog, state, action.copy)
    card = %{card | destination: Spire.CardPlayRule.destination(state, player, card)}
    cost = effective_cost(state, catalog, player, card, action.copy, action.target)

    fixed_zero = is_struct(cost, Quantity) and Quantity.evaluate(cost, state) == 0
    cost = CardCost.payment(cost, action.x_energy)

    {state, payment} = CardCost.pay(state, player, cost)

    {state, body, budgets} =
      begin(state, catalog, player, action.copy, :hand, action.target, nil, %{
        x_energy: action.x_energy || 0,
        fixed_zero: fixed_zero,
        manual_play: 1
      })

    {state, card, body, payment ++ budgets ++ [%{op: :card_started, card: action.copy}]}
  end

  @doc false
  def begin(state, catalog, owner, copy, from, target, override \\ nil, context_overrides \\ %{}) do
    state = CardAbilities.sync(state, catalog, owner)
    card = Catalog.card!(catalog, state, copy)
    forced_copies = Map.get(context_overrides, :forced_copies, 0)

    unless is_integer(forced_copies) and forced_copies >= 0,
      do: raise(ArgumentError, "invalid forced-copy count")

    context =
      Map.merge(play_context(state, owner, copy), Map.delete(context_overrides, :forced_copies))

    context =
      Map.put(context, :card_bonus_context, %{
        owner: owner,
        traits: Spire.CardFilter.traits(card),
        fixed_zero: context.fixed_zero
      })

    {state, budgets} = PowerChange.consume_card_play(state, owner, card)

    {state, copies, replay_trace} =
      if forced_copies > 0 do
        unless Spire.CardFilter.evaluate(Spire.CardFilter.replay_eligible(), card),
          do: raise(ArgumentError, "forced multiplication requires an eligible original")

        {state, forced_copies,
         [
           %{
             op: :explicit_copies_reserved,
             card: copy,
             copies: Quantity.mechanics(Quantity.literal(:count, forced_copies))
           }
         ]}
      else
        PowerChange.consume_replay(state, owner, card)
      end

    {state, modifiers} = PowerChange.consume_card_rules(state, owner, card)
    zones = State.zones!(state, owner)
    unless copy in Map.fetch!(zones, from), do: raise(ArgumentError, "card is not in play source")

    zones =
      if from == :hand,
        do: Zones.remove_hand(zones, copy),
        else: Map.update!(zones, from, &List.delete(&1, copy))

    zones =
      if from == :draw,
        do: %{
          zones
          | known_top: List.delete(zones.known_top, copy),
            known_draw: List.delete(zones.known_draw, copy)
        },
        else: zones

    state = State.put_zones(state, owner, %{zones | playing: zones.playing ++ [copy]})

    state =
      Spire.CardHistory.start(state, owner, copy, card, context.x_energy, context.fixed_zero)

    body =
      if copies > 0 do
        Spire.CardReplay.sequence(owner, copy, target, override || card.body, context, copies)
      else
        bind_body(override || card.body, owner, target, copy, context)
      end

    {state, body, budgets ++ replay_trace ++ modifiers}
  end

  @doc false
  def bind_body(body, owner, target, copy, context) do
    bound =
      body
      |> Program.bind_targets(bindings(owner, target, copy))
      |> Program.bind_play(context)

    Program.sequence([Spire.CardHistory.body_start(owner, copy), bound])
  end

  def complete_or_wait(
        %State{pending_choice: nil, reaction_continuations: [_ | _]} = state,
        player,
        copy,
        card
      ) do
    rule = Spire.FinishCard.new(player, copy, card.kind, card.destination)
    {Program.append_completion(state, rule), %{op: :card_waiting, card: copy}}
  end

  def complete_or_wait(%State{pending_choice: nil} = state, player, copy, card),
    do: finish(state, player, copy, card)

  def complete_or_wait(state, player, copy, card) do
    pending = %{state.pending_choice | completion: %{owner: player, copy: copy, card: card}}
    {%{state | pending_choice: pending}, %{op: :card_waiting, card: copy}}
  end

  @doc false
  def finish(state, player, copy, card) do
    {state, card} = Spire.CardAttachment.finish(state, player, copy, card)
    zones = State.zones!(state, player)
    from = Enum.find(CardMove.zones(), &(copy in Map.fetch!(zones, &1)))

    {state, movement, events} =
      if copy in zones.playing do
        CardMove.transition(
          state,
          CardMove.new(player, copy, :playing, card.destination, :cleanup),
          exhaust_destination: Map.get(card, :exhaust_destination, :exhaust)
        )
      else
        if Map.get(card, :force_destination, false) and
             from != Map.get(card, :exhaust_destination, :exhaust) do
          CardMove.transition(state, CardMove.new(player, copy, from, :exhaust),
            exhaust_destination: Map.get(card, :exhaust_destination, :exhaust)
          )
        else
          # Printed effects may already have moved this physical copy.
          {state, nil, []}
        end
      end

    destination =
      Enum.find(CardMove.zones(), &(copy in Map.fetch!(State.zones!(state, player), &1))) ||
        raise(ArgumentError, "played card has no physical location")

    state = record_completion(state, player, copy, card.kind, events)
    state = if destination == :supply, do: CardAbilities.retire(state, player, copy), else: state
    {state, %{op: :card_cleanup, card: copy, destination: destination, movement: movement}}
  end

  @doc false
  def record_completion(state, player, copy, kind, events \\ []) do
    state = Spire.CardHistory.complete(state, player, copy)

    kind_event =
      case kind do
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

    Reactions.record_window(state, events)
  end

  defp playable_targets(state, player, card) do
    if card.playable and not Power.card_play_blocked?(state, player, card),
      do: targets(state, card.target),
      else: []
  end

  defp targets(_state, :none), do: [nil]

  defp targets(state, :enemy) do
    state.actors
    |> Enum.filter(fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  defp bindings(player, nil, copy), do: %{self: player, source_card: copy}
  defp bindings(player, target, copy), do: %{self: player, target: target, source_card: copy}

  defp play_context(state, player, copy), do: CardCost.play_context(state, player, copy)
end
