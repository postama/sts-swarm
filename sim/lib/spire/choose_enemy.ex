defmodule Spire.ChooseEnemy do
  @moduledoc "A public enemy or occupied-row decision with a scoped chosen-enemy binding."
  alias Spire.{EnemyLayout, EnemySelection, Program, State, Target}
  @enforce_keys [:owner, :scope, :body]
  defstruct [
    :owner,
    :scope,
    :body,
    exclude: [],
    optional: false,
    if_none: %Program{op: :sequence, arguments: []}
  ]

  @type t :: %__MODULE__{}

  def new(owner, scope, body, options \\ []) do
    unless Target.valid?(owner) and scope in [:enemy, :enemy_row],
      do: raise(ArgumentError, "invalid enemy choice")

    _ = Program.mechanics(body)
    exclude = Keyword.get(options, :exclude, [])
    optional = Keyword.get(options, :optional, false)
    if_none = Keyword.get(options, :if_none, Program.sequence([]))

    unless Keyword.keys(options) -- [:exclude, :optional, :if_none] == [] and is_boolean(optional) and
             is_list(exclude) and length(Enum.uniq(exclude)) == length(exclude) and
             Enum.all?(exclude, &Target.valid?/1) and
             (scope == :enemy or exclude == []),
           do: raise(ArgumentError, "invalid enemy choice policies")

    _ = Program.mechanics(if_none)

    %__MODULE__{
      owner: owner,
      scope: scope,
      body: body,
      exclude: exclude,
      optional: optional,
      if_none: if_none
    }
  end

  def bind_targets(choice, bindings),
    do:
      new(
        Target.bind(choice.owner, bindings),
        choice.scope,
        Program.bind_targets(
          choice.body,
          Map.put(bindings, :chosen_enemy, Target.relative(:chosen_enemy))
        ),
        exclude: Enum.map(choice.exclude, &Target.bind(&1, bindings)),
        optional: choice.optional,
        if_none: Program.bind_targets(choice.if_none, bindings)
      )

  def bind(choice, amount),
    do: %{
      choice
      | body: Program.bind(choice.body, amount),
        if_none: Program.bind(choice.if_none, amount)
    }

  def bind_context(choice, context),
    do: %{
      choice
      | body: Program.bind_context(choice.body, context),
        if_none: Program.bind_context(choice.if_none, context)
    }

  def mechanics(choice),
    do: %{
      op: :choose_enemy,
      owner: Target.mechanics(choice.owner),
      scope: choice.scope,
      exclude: Enum.map(choice.exclude, &Target.mechanics/1),
      optional: choice.optional,
      if_none: Program.mechanics(choice.if_none),
      body: Program.mechanics(choice.body)
    }

  def candidates(state, choice) do
    unless State.actor!(state, choice.owner).role == :player,
      do: raise(ArgumentError, "enemy choice owner must be a player")

    Enum.each(choice.exclude, fn id ->
      unless is_binary(id) and State.actor!(state, id).role == :enemy,
        do: raise(ArgumentError, "excluded targets must be bound enemies")
    end)

    enemies = EnemySelection.resolve(state, EnemySelection.all()) -- choice.exclude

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
