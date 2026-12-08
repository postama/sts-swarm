defmodule Spire.Summon do
  @moduledoc "Places new enemies from typed definitions and prepares their opening rules."
  alias Spire.{EnemyDefinition, EnemyIntent, EnemyPool, Program, Quantity, State, Target}

  @enforce_keys [:owner, :roster, :count]
  defstruct [
    :owner,
    :roster,
    :count,
    :limit,
    :group,
    :pool,
    placement: :right,
    hidden_roster: false,
    inherit_boss: false,
    on_arrival: nil
  ]

  @type t :: %__MODULE__{}

  def new(owner, roster, %Quantity{unit: :count} = count, options \\ [])
      when is_list(roster) and roster != [] do
    rule = struct!(__MODULE__, Keyword.merge(options, owner: owner, roster: roster, count: count))
    if rule.on_arrival, do: Program.mechanics(rule.on_arrival)

    unless Target.valid?(owner) and Enum.all?(roster, &is_struct(&1, EnemyDefinition)) and
             (is_nil(rule.limit) or (is_integer(rule.limit) and rule.limit > 0)) and
             (is_nil(rule.group) or is_binary(rule.group)) and
             (is_nil(rule.pool) or is_binary(rule.pool)) and rule.placement in [:left, :right] and
             is_boolean(rule.hidden_roster) and is_boolean(rule.inherit_boss) do
      raise ArgumentError, "invalid enemy summon rule"
    end

    rule
  end

  def bind_targets(rule, bindings) do
    %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        count: Quantity.bind_targets(rule.count, bindings)
    }
  end

  def mechanics(%__MODULE__{} = rule) do
    %{
      op: :summon_enemy,
      owner: Target.mechanics(rule.owner),
      roster:
        if(rule.hidden_roster, do: [], else: Enum.map(rule.roster, &EnemyDefinition.mechanics/1)),
      hidden_roster: rule.hidden_roster,
      inherit_boss: rule.inherit_boss,
      on_arrival: if(rule.on_arrival, do: Program.mechanics(rule.on_arrival)),
      count: Quantity.mechanics(rule.count),
      limit: if(rule.limit, do: Quantity.mechanics(Quantity.literal(:count, rule.limit))),
      placement: rule.placement,
      selection: if(rule.pool, do: :draw_without_replacement, else: :ordered)
    }
  end

  def pending_count(state, rule) do
    requested = Quantity.evaluate(rule.count, state)

    unless is_integer(requested) and requested >= 0,
      do: raise(ArgumentError, "invalid summon count")

    if rule.limit do
      max(0, min(requested, rule.limit - living_count(state, rule.owner, rule.group)))
    else
      requested
    end
  end

  def uncertain?(rule, count),
    do: count > 0 and (rule.hidden_roster or (not is_nil(rule.pool) and length(rule.roster) > 1))

  def living_count(state, owner, group \\ nil) do
    Enum.count(state.summons, fn {id, summon} ->
      summon.owner == owner and (is_nil(group) or summon.group == group) and
        State.actor!(state, id).hp > 0
    end)
  end

  def resolve(state, rule, count) do
    unless State.actor!(state, rule.owner).role == :enemy,
      do: raise(ArgumentError, "summoner must be an enemy")

    player = Enum.find_value(state.actors, fn {id, actor} -> if actor.role == :player, do: id end)

    if rule.inherit_boss and count > 1,
      do: raise(ArgumentError, "only one replacement can inherit the Boss position")

    {spawned, state} =
      Enum.map_reduce(Enum.take(Stream.cycle(rule.roster), count), state, fn fallback, current ->
        {enemy, current} = select(current, rule, fallback)
        index = next_index(current, current.next_summon)
        id = actor_id(index)

        entry = %{
          definition: enemy,
          owner: rule.owner,
          group: rule.group,
          placement: rule.placement,
          index: index
        }

        row = Map.fetch!(current.enemy_layout.rows, rule.owner)
        bosses = current.enemy_layout.bosses

        bosses =
          if rule.inherit_boss and rule.owner in bosses,
            do: Enum.sort([id | List.delete(bosses, rule.owner)]),
            else: bosses

        next = %{
          current
          | actors: Map.put(current.actors, id, EnemyDefinition.actor(enemy)),
            enemy_layout: %{
              current.enemy_layout
              | rows: Map.put(current.enemy_layout.rows, id, row),
                bosses: bosses
            },
            summons: Map.put(current.summons, id, entry),
            next_summon: index + 1
        }

        {{id, enemy.pattern.setup}, EnemyIntent.insert_summon(next, id, enemy.pattern, player)}
      end)

    setup =
      Enum.map(spawned, fn {id, start} ->
        body = if rule.on_arrival, do: Program.sequence([start, rule.on_arrival]), else: start
        Program.bind_targets(body, EnemyIntent.bindings(id, player))
      end)

    {state, Program.sequence(setup),
     %{op: :summon_enemy, owner: rule.owner, enemies: Enum.map(spawned, &elem(&1, 0))}}
  end

  def validate_state!(state) do
    unless is_map(state.summons) and is_integer(state.next_summon) and state.next_summon > 0 and
             is_map(state.summon_pools) and Enum.all?(state.summon_pools, &valid_pool?/1) do
      raise ArgumentError, "invalid enemy summon storage"
    end

    for {id, entry} <- state.summons do
      unless match?(%{definition: %EnemyDefinition{}}, entry) and
               is_integer(entry.index) and entry.index in 1..(state.next_summon - 1)//1 and
               id == actor_id(entry.index) and id != entry.owner and
               match?(%Spire.Actor{role: :enemy}, Map.get(state.actors, id)) and
               match?(%Spire.Actor{role: :enemy}, Map.get(state.actors, entry.owner)) and
               (is_nil(entry.group) or is_binary(entry.group)) and
               entry.placement in [:left, :right] do
        raise ArgumentError, "invalid summoned enemy"
      end

      if Map.has_key?(state.summons, entry.owner) and
           state.summons[entry.owner].index >= entry.index,
         do: raise(ArgumentError, "a summoned enemy must follow its summoner")
    end

    state
  end

  defp valid_pool?({key, remaining}),
    do:
      is_binary(key) and is_list(remaining) and Enum.all?(remaining, &is_binary/1) and
        Enum.uniq(remaining) == remaining

  defp select(state, %{pool: nil}, fallback), do: {fallback, state}

  defp select(state, rule, _fallback) do
    pool =
      EnemyPool.new(
        rule.pool,
        rule.roster |> Enum.with_index() |> Enum.map(fn {_, i} -> Integer.to_string(i) end)
      )

    {selected, pools, rng} = EnemyPool.draw(pool, state.summon_pools, state.rng)

    {Enum.fetch!(rule.roster, String.to_integer(selected)),
     %{state | summon_pools: pools, rng: rng}}
  end

  defp next_index(state, index) do
    if Map.has_key?(state.actors, actor_id(index)), do: next_index(state, index + 1), else: index
  end

  defp actor_id(index), do: "@summon/" <> Integer.to_string(index)
end
