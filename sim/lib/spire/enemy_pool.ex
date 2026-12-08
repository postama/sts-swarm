defmodule Spire.EnemyPool do
  @moduledoc "A shuffled enemy variant pool with explicit, independently carried draw state."
  alias Spire.RNG

  @enforce_keys [:key, :variants]
  defstruct [:key, :variants]

  def new(key, variants) when is_binary(key) and is_list(variants) and variants != [] do
    unless key != "" and Enum.all?(variants, &(is_binary(&1) and &1 != "")) and
             Enum.uniq(variants) == variants do
      raise ArgumentError, "enemy pool requires nonempty, unique variant keys"
    end

    %__MODULE__{key: key, variants: variants}
  end

  @doc "Draw without replacement, refilling from the same definition only when exhausted."
  def draw(%__MODULE__{} = pool, remaining_by_pool, %RNG{} = rng) do
    {remaining, rng} =
      case Map.get(remaining_by_pool, pool.key, []) do
        [] ->
          RNG.shuffle(rng, pool.variants)

        remaining ->
          unless is_list(remaining) and Enum.uniq(remaining) == remaining and
                   Enum.all?(remaining, &(&1 in pool.variants)),
                 do: raise(ArgumentError, "invalid remaining enemy variants")

          {remaining, rng}
      end

    [selected | rest] = remaining
    {selected, Map.put(remaining_by_pool, pool.key, rest), rng}
  end
end
