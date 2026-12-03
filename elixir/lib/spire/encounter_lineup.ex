defmodule Spire.EncounterLineup do
  @moduledoc "A registered encounter's slots, rewards and optional variant pools before setup."
  alias Spire.{Encounter, EnemyPool, RNG}

  @enforce_keys [:key, :slots, :reward]
  defstruct [:key, :slots, :reward, bosses: [], ascension: 0]

  @doc "Resolve monster references and physical variant draws before creating combat."
  def prepare(%__MODULE__{} = lineup, monsters, pools, remaining, %RNG{} = rng) do
    {members, {remaining, rng}} =
      Enum.map_reduce(lineup.slots, {remaining, rng}, fn
        {monster, row, nil}, draws ->
          {{Map.fetch!(monsters, monster), row}, draws}

        {monster, row, pool_key}, {remaining, rng} ->
          pool = Map.fetch!(pools, pool_key)

          if hd(pool.variants) != monster,
            do: raise(ArgumentError, "encounter slot baseline must be its pool's first variant")

          {variant, remaining, rng} = EnemyPool.draw(pool, remaining, rng)
          {{Map.fetch!(monsters, variant), row}, {remaining, rng}}
      end)

    encounter =
      Encounter.new(lineup.key, members,
        bosses: lineup.bosses,
        reward: lineup.reward,
        ascension: lineup.ascension
      )

    {encounter, remaining, rng}
  end
end
