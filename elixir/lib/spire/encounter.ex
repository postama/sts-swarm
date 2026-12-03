defmodule Spire.Encounter do
  @moduledoc "Immutable solo encounter placement and construction through the standard combat entry point."
  alias Spire.{Actor, Catalog, Combat, EncounterReward, EnemyDefinition, EnemyLayout, State}

  @enforce_keys [:key, :members]
  defstruct [:key, :members, :reward, bosses: [], ascension: 0]
  @type t :: %__MODULE__{}

  def new(key, members, options \\ [])
      when is_binary(key) and key != "" and is_list(members) and members != [] do
    {boss, options} = Keyword.pop(options, :boss)
    options = Keyword.put_new(options, :bosses, List.wrap(boss))
    encounter = struct!(__MODULE__, Keyword.merge(options, key: key, members: members))

    unless Enum.all?(members, fn
             {%EnemyDefinition{}, row} when is_integer(row) and row >= 0 -> true
             _ -> false
           end) and encounter.ascension in 0..20 and
             is_list(encounter.bosses) and Enum.uniq(encounter.bosses) == encounter.bosses and
             Enum.all?(encounter.bosses, &(is_integer(&1) and &1 in 0..(length(members) - 1))) do
      raise ArgumentError, "invalid encounter placement"
    end

    if encounter.reward, do: EncounterReward.validate!(encounter.reward)

    encounter
  end

  @doc "Builds Combat from a prepared player state. Member position determines physical instance identity."
  def combat(
        %__MODULE__{} = encounter,
        %State{} = state,
        %Catalog{} = catalog,
        player,
        options \\ []
      ) do
    unless match?(%{^player => %Actor{role: :player}}, state.actors) and
             map_size(state.actors) == 1,
           do: raise(ArgumentError, "encounter requires a prepared solo player state")

    {ids, {actors, rules, rows}} =
      encounter.members
      |> Enum.with_index()
      |> Enum.map_reduce({state.actors, %{}, %{}}, fn {{enemy, row}, index},
                                                      {actors, rules, rows} ->
        id = "@enemy/" <> Integer.to_string(index)

        if id == player, do: raise(ArgumentError, "player ID collides with enemy placement")

        {id,
         {Map.put(actors, id, EnemyDefinition.actor(enemy)), Map.put(rules, id, enemy.pattern),
          Map.put(rows, id, row)}}
      end)

    bosses = Enum.map(encounter.bosses, &Enum.fetch!(ids, &1)) |> Enum.sort()
    layout = EnemyLayout.validate!(%{state.enemy_layout | rows: rows, bosses: bosses}, actors)
    reward = EncounterReward.for_combat(encounter.reward, bosses, encounter.ascension)

    Combat.new(
      %{state | actors: actors, enemy_layout: layout},
      catalog,
      player,
      ids,
      rules,
      Keyword.put(options, :encounter_reward, reward)
    )
  end
end
