defmodule Spire.EnemyLayout do
  @moduledoc "Public enemy row membership and shared Bosses. Row zero is the top row."
  defstruct rows: %{}, bosses: [], player_rows: %{}

  @type t :: %__MODULE__{
          rows: %{String.t() => non_neg_integer()},
          bosses: [String.t()],
          player_rows: %{String.t() => non_neg_integer()}
        }

  def new(actors) do
    rows = for {id, actor} <- actors, actor.role == :enemy, into: %{}, do: {id, 0}
    validate!(%__MODULE__{rows: rows}, actors)
  end

  def validate!(%__MODULE__{} = layout, actors) do
    enemies = for {id, actor} <- actors, actor.role == :enemy, do: id

    unless is_map(layout.rows) and Enum.sort(Map.keys(layout.rows)) == Enum.sort(enemies) and
             Enum.all?(layout.rows, fn {_id, row} -> is_integer(row) and row >= 0 end) and
             is_map(layout.player_rows) and
             Enum.all?(layout.player_rows, fn {id, row} ->
               match?(%{role: :player}, actors[id]) and is_integer(row) and row >= 0
             end) and
             is_list(layout.bosses) and layout.bosses == Enum.sort(Enum.uniq(layout.bosses)) and
             Enum.all?(layout.bosses, &(&1 in enemies)),
           do:
             raise(
               ArgumentError,
               "enemy layout must cover exactly enemies with nonnegative rows and enemy Bosses"
             )

    layout
  end

  def row!(state, enemy) do
    layout = validate!(state.enemy_layout, state.actors)
    Map.fetch!(layout.rows, enemy)
  end

  def put_player_row(state, player, row) do
    layout =
      validate!(
        %{state.enemy_layout | player_rows: Map.put(state.enemy_layout.player_rows, player, row)},
        state.actors
      )

    %{state | enemy_layout: layout}
  end

  def validate_distinct_rows!(state) do
    rows =
      for {id, row} <- state.enemy_layout.rows,
          Spire.Power.facing_role?(state, id, :distinct_enemy_rows),
          do: row

    unless Enum.uniq(rows) == rows,
      do: raise(ArgumentError, "enemies marked for different rows cannot share a row")

    state
  end

  def put_row(state, enemy, row) do
    _ = row!(state, enemy)

    layout =
      validate!(
        %{state.enemy_layout | rows: Map.put(state.enemy_layout.rows, enemy, row)},
        state.actors
      )

    %{state | enemy_layout: layout}
  end

  def put_boss(state, enemy) do
    layout = validate!(%{state.enemy_layout | bosses: List.wrap(enemy)}, state.actors)
    %{state | enemy_layout: layout}
  end

  @doc "Derives action order from rows and left-to-right placement, with delayed moves and then the Bosses."
  def action_order(%__MODULE__{} = layout, placement, acts_last?) do
    Enum.sort_by(placement, fn id ->
      if id in layout.bosses,
        do: {true, false, 0},
        else: {false, acts_last?.(id), Map.fetch!(layout.rows, id)}
    end)
  end

  @doc "Living enemies affected by a row effect, including all living Bosses."
  def members(state, row) do
    unless is_integer(row) and row >= 0,
      do: raise(ArgumentError, "row must be a nonnegative integer")

    layout = validate!(state.enemy_layout, state.actors)

    layout.rows
    |> Enum.filter(fn {id, assigned} ->
      state.actors[id].hp > 0 and (assigned == row or id in layout.bosses)
    end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  def observe(state) do
    layout = validate!(state.enemy_layout, state.actors)
    %{rows: layout.rows, bosses: layout.bosses, player_rows: layout.player_rows}
  end
end
