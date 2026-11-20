defmodule Spire.ChooseEnemy do
  @moduledoc "A public enemy or occupied-row decision with a scoped chosen-enemy binding."
  alias Spire.{EnemyLayout, EnemySelection, Program, State, Target}
  @enforce_keys [:owner, :scope, :body]
  defstruct [:owner, :scope, :body]
  @type t :: %__MODULE__{}

  def new(owner, scope, body) do
    unless Target.valid?(owner) and scope in [:enemy, :enemy_row],
      do: raise(ArgumentError, "invalid enemy choice")

    _ = Program.mechanics(body)
    %__MODULE__{owner: owner, scope: scope, body: body}
  end

  def bind_targets(choice, bindings),
    do:
      new(
        Target.bind(choice.owner, bindings),
        choice.scope,
        Program.bind_targets(
          choice.body,
          Map.put(bindings, :chosen_enemy, Target.relative(:chosen_enemy))
        )
      )

  def bind(choice, amount), do: new(choice.owner, choice.scope, Program.bind(choice.body, amount))

  def bind_context(choice, context),
    do: new(choice.owner, choice.scope, Program.bind_context(choice.body, context))

  def mechanics(choice),
    do: %{
      op: :choose_enemy,
      owner: Target.mechanics(choice.owner),
      scope: choice.scope,
      body: Program.mechanics(choice.body)
    }

  def candidates(state, choice) do
    unless State.actor!(state, choice.owner).role == :player,
      do: raise(ArgumentError, "enemy choice owner must be a player")

    enemies = EnemySelection.resolve(state, EnemySelection.all())

    if choice.scope == :enemy do
      enemies
    else
      enemies
      |> Enum.group_by(&EnemyLayout.row!(state, &1))
      |> Enum.map(fn {_row, members} -> Enum.min(members) end)
      |> Enum.sort()
    end
  end
end
