defmodule Spire.EnemyIntent do
  @moduledoc "Public selected move bodies, shared by intent queries and combat execution."
  alias Spire.{Condition, Program, Quantity, State}

  @doc "Binds row and party targets to the one player in solo combat."
  def bindings(enemy, player),
    do: %{self: enemy, target: player, all_players: player, row_player: player}

  def selected(combat) do
    for {id, track} <- combat.enemy_tracks, not is_nil(track.selection), into: %{} do
      move = Spire.EnemyPattern.move(combat.enemy_rules[id], track)
      {id, Program.bind_targets(move.body, bindings(id, combat.player))}
    end
  end

  def sync(combat), do: %{combat | state: %{combat.state | enemy_intents: selected(combat)}}

  def validate_state!(state) do
    unless is_map(state.enemy_intents), do: raise(ArgumentError, "invalid enemy intents")

    for {id, rule} <- state.enemy_intents do
      unless State.actor!(state, id).role == :enemy,
        do: raise(ArgumentError, "intent owner must be an enemy")

      _ = Program.mechanics(rule)
      _ = Program.bind_targets(rule, %{})
    end

    state
  end

  def hit_count(state, enemy) do
    unless State.actor!(state, enemy).role == :enemy,
      do: raise(ArgumentError, "intent query requires an enemy")

    if State.actor!(state, enemy).hp == 0,
      do: 0,
      else: count(Map.fetch!(state.enemy_intents, enemy), state, enemy)
  end

  def attacking_count(state) do
    state.actors
    |> Enum.count(fn {id, actor} ->
      actor.role == :enemy and actor.hp > 0 and hit_count(state, id) > 0
    end)
  end

  defp count(%Program{op: :sequence, arguments: rules}, state, enemy),
    do: Enum.sum(Enum.map(rules, &count(&1, state, enemy)))

  defp count(
         %Program{op: :hits, arguments: [source, targets, amounts, repeats, _kind]},
         state,
         enemy
       ) do
    if source == enemy and is_list(targets) and
         Enum.any?(targets, &(State.actor!(state, &1).role == :player)),
       do: length(amounts) * Quantity.evaluate(repeats, state),
       else: 0
  end

  defp count(%Program{op: :repeat, arguments: [repeats, body]}, state, enemy),
    do: Quantity.evaluate(repeats, state) * count(body, state, enemy)

  defp count(%Program{op: :conditional, arguments: [condition, yes, no]}, state, enemy),
    do: count(if(Condition.evaluate(condition, state), do: yes, else: no), state, enemy)

  defp count(%Program{op: :snapshot, arguments: [quantity, body]}, state, enemy) do
    saved = Quantity.literal(quantity.unit, Quantity.evaluate(quantity, state))
    count(Program.bind_context(body, %{saved_quantity: saved}), state, enemy)
  end

  defp count(%Program{}, _state, _enemy),
    do: raise(ArgumentError, "intent hit query does not support this move composition")

  # Atomic resource changes and direct damage have no Attack hit icons.
  defp count(%Spire.Effect{}, _state, _enemy), do: 0
  defp count(%Spire.PowerChange{}, _state, _enemy), do: 0
  defp count(%Spire.Deferred{}, _state, _enemy), do: 0
  defp count(%Spire.EnemyEscape{}, _state, _enemy), do: 0
  defp count(%Spire.Summon{}, _state, _enemy), do: 0
  defp count(%Spire.Shuffle{}, _state, _enemy), do: 0
  defp count(%Spire.CardSupply{}, _state, _enemy), do: 0

  defp count(_rule, _state, _enemy),
    do: raise(ArgumentError, "intent hit query does not support this move composition")
end
