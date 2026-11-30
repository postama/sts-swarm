defmodule Spire.EnemyPattern do
  @moduledoc "Shared fixed, die, opening-script, looping and conditional enemy patterns."
  alias Spire.{Condition, Effect, EnemyMove, EnemyTrack, Program}

  defstruct script: [],
            die_moves: [],
            loop_start: nil,
            setup: %Program{op: :sequence, arguments: []}

  @type t :: %__MODULE__{}

  def new(options) do
    pattern = struct!(__MODULE__, options)
    _ = Program.mechanics(pattern.setup)

    unless is_list(pattern.script) and is_list(pattern.die_moves) and
             pattern.script ++ pattern.die_moves != [] and
             Enum.all?(pattern.script ++ pattern.die_moves, &is_struct(&1, EnemyMove)) and
             Enum.all?(pattern.script, &(&1.faces == [])) do
      raise ArgumentError, "invalid enemy pattern"
    end

    faces = Enum.flat_map(pattern.die_moves, & &1.faces)

    unless pattern.die_moves == [] or Enum.sort(faces) == Enum.to_list(1..6),
      do: raise(ArgumentError, "die moves must cover all six faces exactly once")

    unless is_nil(pattern.loop_start) or
             (pattern.die_moves == [] and index?(pattern.loop_start, pattern.script)),
           do: raise(ArgumentError, "invalid script loop position")

    for move <- pattern.script ++ pattern.die_moves do
      pointers =
        [move.next_index | Enum.map(move.branches, &elem(&1, 1))] |> Enum.reject(&is_nil/1)

      unless Enum.all?(pointers, &index?(&1, pattern.script)),
        do: raise(ArgumentError, "enemy transition points outside the script")
    end

    pattern
  end

  def fixed(body), do: new(script: [EnemyMove.new(body)], loop_start: 0)
  def coerce(%__MODULE__{} = pattern), do: new(Map.to_list(Map.from_struct(pattern)))
  def coerce(%Program{} = body), do: fixed(body)
  def coerce(%Effect{} = body), do: fixed(body)

  def select(%__MODULE__{} = pattern, %EnemyTrack{} = track, face) do
    selection =
      cond do
        not is_nil(track.forced_index) ->
          %{kind: :script, index: track.forced_index}

        pattern.script != [] and
            (pattern.die_moves == [] or track.turns_taken < length(pattern.script)) ->
          index =
            cond do
              track.turns_taken < length(pattern.script) ->
                track.turns_taken

              not is_nil(pattern.loop_start) ->
                pattern.loop_start +
                  rem(
                    track.turns_taken - pattern.loop_start,
                    length(pattern.script) - pattern.loop_start
                  )

              true ->
                length(pattern.script) - 1
            end

          %{kind: :script, index: index}

        true ->
          die_selection!(pattern, face)
      end

    validate_track!(pattern, %{track | selection: selection})
  end

  def reselect_die(pattern, %EnemyTrack{selection: %{kind: :die}} = track, face)
      when face in 1..6 do
    if face in move(pattern, track).faces,
      do: track,
      else: %{track | selection: die_selection!(pattern, face)}
  end

  def reselect_die(_pattern, track, _face), do: track

  defp die_selection!(pattern, face) do
    index = Enum.find_index(pattern.die_moves, &(face in &1.faces))
    if is_nil(index), do: raise(ArgumentError, "die-selected intent needs an observed face")
    %{kind: :die, index: index}
  end

  def move(%__MODULE__{} = pattern, %EnemyTrack{selection: %{kind: kind, index: index}}),
    do: Enum.fetch!(if(kind == :script, do: pattern.script, else: pattern.die_moves), index)

  def advance(pattern, track, state, bindings) do
    move = move(pattern, track)

    branch =
      Enum.find(move.branches, fn {condition, _index} ->
        Condition.evaluate(Condition.bind_targets(condition, bindings), state)
      end)

    next = if is_nil(branch), do: move.next_index, else: elem(branch, 1)
    %{track | turns_taken: track.turns_taken + 1, forced_index: next}
  end

  def validate_track!(pattern, %EnemyTrack{} = track) do
    unless is_integer(track.turns_taken) and track.turns_taken >= 0 and
             (is_nil(track.forced_index) or index?(track.forced_index, pattern.script)) do
      raise ArgumentError, "invalid enemy pattern state"
    end

    case track.selection do
      nil ->
        :ok

      %{kind: kind, index: index}
      when map_size(track.selection) == 2 and kind in [:script, :die] ->
        unless index?(index, if(kind == :script, do: pattern.script, else: pattern.die_moves)),
          do: raise(ArgumentError, "selected move outside enemy pattern")

      _ ->
        raise ArgumentError, "invalid enemy selection"
    end

    track
  end

  def mechanics(%__MODULE__{} = pattern),
    do: %{
      script: Enum.map(pattern.script, &EnemyMove.mechanics/1),
      die_moves: Enum.map(pattern.die_moves, &EnemyMove.mechanics/1),
      loop_start: pattern.loop_start,
      setup: Program.mechanics(pattern.setup)
    }

  defp index?(index, items), do: is_integer(index) and index >= 0 and index < length(items)
end
