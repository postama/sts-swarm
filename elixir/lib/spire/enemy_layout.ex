defmodule Spire.EnemyLayout do
  @moduledoc "Public enemy row membership and the shared Boss. Row zero is the top row."
  defstruct rows: %{}, boss: nil
  @type t :: %__MODULE__{rows: %{String.t() => non_neg_integer()}, boss: String.t() | nil}

  def new(actors) do
    rows = for {id, actor} <- actors, actor.role == :enemy, into: %{}, do: {id, 0}
    validate!(%__MODULE__{rows: rows}, actors)
  end

  def validate!(%__MODULE__{} = layout, actors) do
    enemies = for {id, actor} <- actors, actor.role == :enemy, do: id

    unless is_map(layout.rows) and Enum.sort(Map.keys(layout.rows)) == Enum.sort(enemies) and
             Enum.all?(layout.rows, fn {_id, row} -> is_integer(row) and row >= 0 end) and
             (is_nil(layout.boss) or layout.boss in enemies),
           do:
             raise(
               ArgumentError,
               "enemy layout must cover exactly enemies with nonnegative rows and an optional enemy Boss"
             )

    layout
  end

  def row!(state, enemy) do
    layout = validate!(state.enemy_layout, state.actors)
    Map.fetch!(layout.rows, enemy)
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
    layout = validate!(%{state.enemy_layout | boss: enemy}, state.actors)
    %{state | enemy_layout: layout}
  end

  @doc "Derives action order from rows and left-to-right placement, with delayed moves and then the Boss."
  def action_order(%__MODULE__{} = layout, placement, acts_last?) do
    Enum.sort_by(placement, fn id ->
      {id == layout.boss, acts_last?.(id), Map.fetch!(layout.rows, id)}
    end)
  end

  @doc "Living enemies affected by a row effect, including a living Boss once regardless of its assigned row."
  def members(state, row) do
    unless is_integer(row) and row >= 0,
      do: raise(ArgumentError, "row must be a nonnegative integer")

    layout = validate!(state.enemy_layout, state.actors)

    layout.rows
    |> Enum.filter(fn {id, assigned} ->
      state.actors[id].hp > 0 and (assigned == row or id == layout.boss)
    end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  def observe(state) do
    layout = validate!(state.enemy_layout, state.actors)
    %{rows: layout.rows, boss: layout.boss}
  end
end
