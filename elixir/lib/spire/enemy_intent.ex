defmodule Spire.EnemyIntent do
  @moduledoc "Public selected move bodies, shared by intent queries and combat execution."
  alias Spire.{Condition, EnemyPattern, EnemySelection, EnemyTrack, Program, Quantity, State}

  @doc "Binds row and party targets to the one player in solo combat."
  def bindings(enemy, player),
    do: %{self: enemy, target: player, all_players: player, row_player: player}

  def selected(combat) do
    for {id, track} <- combat.enemy_tracks, not is_nil(track.selection), into: %{} do
      {id, selected_body(combat.enemy_rules[id], track, id, combat.player)}
    end
  end

  def sync(combat) do
    die_intents =
      for {id, track} <- combat.enemy_tracks,
          track.selection && track.selection.kind == :die,
          into: %{} do
        {id, die_bodies(combat.enemy_rules[id], id, combat.player)}
      end

    %{
      combat
      | state: %{combat.state | enemy_intents: selected(combat), enemy_die_intents: die_intents}
    }
  end

  def insert_summon(state, id, pattern, player) do
    if state.die.face do
      track = EnemyPattern.select(pattern, %EnemyTrack{}, state.die.face)
      intents = Map.put(state.enemy_intents, id, selected_body(pattern, track, id, player))

      die_intents =
        if track.selection.kind == :die,
          do: Map.put(state.enemy_die_intents, id, die_bodies(pattern, id, player)),
          else: state.enemy_die_intents

      %{state | enemy_intents: intents, enemy_die_intents: die_intents}
    else
      %{state | enemy_intents: Map.put(state.enemy_intents, id, Program.sequence([]))}
    end
  end

  def reselect_die(state) do
    intents =
      Enum.reduce(state.enemy_die_intents, state.enemy_intents, fn {id, groups}, intents ->
        %{body: body} = Enum.find(groups, &(state.die.face in &1.faces))
        Map.put(intents, id, body)
      end)

    %{state | enemy_intents: intents}
  end

  defp selected_body(pattern, track, id, player),
    do: Program.bind_targets(EnemyPattern.move(pattern, track).body, bindings(id, player))

  defp die_bodies(pattern, id, player) do
    Enum.map(pattern.die_moves, fn move ->
      %{faces: move.faces, body: Program.bind_targets(move.body, bindings(id, player))}
    end)
  end

  def validate_state!(state) do
    unless is_map(state.enemy_intents) and is_map(state.enemy_die_intents),
      do: raise(ArgumentError, "invalid enemy intents")

    for {id, rule} <- state.enemy_intents do
      unless State.actor!(state, id).role == :enemy,
        do: raise(ArgumentError, "intent owner must be an enemy")

      _ = Program.mechanics(rule)
      _ = Program.bind_targets(rule, %{})
    end

    for {id, groups} <- state.enemy_die_intents do
      unless Map.has_key?(state.enemy_intents, id) and
               Enum.sort(Enum.flat_map(groups, & &1.faces)) == Enum.to_list(1..6),
             do: raise(ArgumentError, "invalid enemy die intents")

      Enum.each(groups, &Program.bind_targets(&1.body, %{}))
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
      actor.role == :enemy and actor.hp > 0 and Map.has_key?(state.enemy_intents, id) and
        hit_count(state, id) > 0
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

  # A support action can select attackers without itself contributing to their hit counts.
  defp count(%Program{op: :each_enemy, arguments: [selection, body]}, state, enemy) do
    if includes_hits?(body) do
      state
      |> EnemySelection.resolve(selection)
      |> Enum.sum_by(fn selected ->
        body |> Program.bind_targets(%{chosen_enemy: selected}) |> count(state, enemy)
      end)
    else
      0
    end
  end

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

  defp includes_hits?(%Program{op: :hits}), do: true
  defp includes_hits?(%Program{arguments: arguments}), do: Enum.any?(arguments, &includes_hits?/1)
  defp includes_hits?(_), do: false
end
