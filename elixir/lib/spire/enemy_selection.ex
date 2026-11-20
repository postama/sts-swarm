defmodule Spire.EnemySelection do
  @moduledoc "A structured set of living enemies: all enemies, or an anchor's row plus the Boss."
  alias Spire.{EnemyLayout, Target}
  @enforce_keys [:scope]
  defstruct [:scope, :anchor]
  @type t :: %__MODULE__{}

  def all, do: %__MODULE__{scope: :all_enemies}

  def row(anchor) do
    unless Target.valid?(anchor), do: raise(ArgumentError, "invalid row anchor")
    %__MODULE__{scope: :enemy_row, anchor: anchor}
  end

  def bind_targets(%__MODULE__{scope: :all_enemies, anchor: nil}, _bindings), do: all()

  def bind_targets(%__MODULE__{scope: :enemy_row, anchor: anchor}, bindings),
    do: row(Target.bind(anchor, bindings))

  def mechanics(%__MODULE__{scope: :all_enemies, anchor: nil}), do: %{scope: :all_enemies}

  def mechanics(%__MODULE__{scope: :enemy_row, anchor: anchor}),
    do: %{scope: :enemy_row, anchor: Target.mechanics(anchor)}

  def resolve(state, %__MODULE__{scope: :all_enemies, anchor: nil}) do
    state.actors
    |> Enum.filter(fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  def resolve(state, %__MODULE__{scope: :enemy_row, anchor: anchor}),
    do: EnemyLayout.members(state, EnemyLayout.row!(state, anchor))
end
