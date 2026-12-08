defmodule Spire.EnemySelection do
  @moduledoc "A structured set of living enemies, optionally defined relative to an anchor."
  alias Spire.{Actor, EnemyIntent, EnemyLayout, Target}
  @enforce_keys [:scope]
  defstruct [:scope, :anchor, :trait]
  @type t :: %__MODULE__{}

  def all, do: %__MODULE__{scope: :all_enemies}

  def row(anchor), do: anchored(:enemy_row, anchor)
  def other(anchor), do: anchored(:other_enemies, anchor)
  def other_attacking(anchor), do: anchored(:other_attacking_enemies, anchor)
  def summoner(anchor), do: anchored(:summoner, anchor)

  def ally_in_row(anchor, trait) do
    unless trait in Actor.enemy_traits(), do: raise(ArgumentError, "invalid enemy trait")
    %{anchored(:ally_in_row, anchor) | trait: trait}
  end

  defp anchored(scope, anchor) do
    unless Target.valid?(anchor), do: raise(ArgumentError, "invalid enemy selector anchor")
    %__MODULE__{scope: scope, anchor: anchor}
  end

  def bind_targets(%__MODULE__{scope: :all_enemies, anchor: nil}, _bindings), do: all()

  def bind_targets(%__MODULE__{scope: :ally_in_row, anchor: anchor, trait: trait}, bindings),
    do: ally_in_row(Target.bind(anchor, bindings), trait)

  def bind_targets(%__MODULE__{scope: scope, anchor: anchor}, bindings),
    do: anchored(scope, Target.bind(anchor, bindings))

  def mechanics(%__MODULE__{scope: :all_enemies, anchor: nil}), do: %{scope: :all_enemies}

  def mechanics(%__MODULE__{scope: :ally_in_row, anchor: anchor, trait: trait}),
    do: %{scope: :ally_in_row, anchor: Target.mechanics(anchor), trait: trait}

  def mechanics(%__MODULE__{scope: scope, anchor: anchor})
      when scope in [:enemy_row, :other_enemies, :other_attacking_enemies, :summoner],
      do: %{scope: scope, anchor: Target.mechanics(anchor)}

  def resolve(state, %__MODULE__{scope: :all_enemies, anchor: nil}) do
    state.actors
    |> Enum.filter(fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  def resolve(state, %__MODULE__{scope: :enemy_row, anchor: anchor}),
    do: EnemyLayout.members(state, EnemyLayout.row!(state, anchor))

  def resolve(state, %__MODULE__{scope: :other_enemies, anchor: anchor}),
    do: List.delete(resolve(state, all()), anchor)

  def resolve(state, %__MODULE__{scope: :other_attacking_enemies, anchor: anchor}),
    do: Enum.filter(resolve(state, other(anchor)), &(EnemyIntent.hit_count(state, &1) > 0))

  def resolve(state, %__MODULE__{scope: :ally_in_row} = selection),
    do: Enum.filter(row_allies(state, selection), &(state.actors[&1].hp > 0))

  def resolve(state, %__MODULE__{scope: :summoner, anchor: anchor}) do
    case Map.get(state.summons, anchor) do
      %{owner: owner} -> if(state.actors[owner].hp > 0, do: [owner], else: [])
      nil -> []
    end
  end

  def defeated_ally?(state, %__MODULE__{scope: :ally_in_row} = selection) do
    Enum.any?(
      row_allies(state, selection),
      &(state.actors[&1].hp == 0 and &1 not in state.escaped)
    )
  end

  defp row_allies(state, %__MODULE__{anchor: anchor, trait: trait}) do
    row = EnemyLayout.row!(state, anchor)

    for {id, ^row} <- Enum.sort(state.enemy_layout.rows),
        id != anchor,
        trait in state.actors[id].enemy_traits,
        do: id
  end
end
