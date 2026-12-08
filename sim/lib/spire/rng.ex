defmodule Spire.RNG do
  @moduledoc """
  Immutable SplitMix64 stream, bit-for-bit compatible with Python game.rng.
  This is a replay mechanism, not a claim about Java seed permutations.
  """
  import Bitwise
  @enforce_keys [:state]
  defstruct [:state]
  @type t :: %__MODULE__{state: non_neg_integer()}
  @mask (1 <<< 64) - 1

  @spec new(integer()) :: t()
  def new(seed) when is_integer(seed), do: %__MODULE__{state: band(seed, @mask)}

  @spec next53(t()) :: {non_neg_integer(), t()}
  def next53(%__MODULE__{state: state}) do
    state = band(state + 0x9E3779B97F4A7C15, @mask)
    z = band(bxor(state, state >>> 30) * 0xBF58476D1CE4E5B9, @mask)
    z = band(bxor(z, z >>> 27) * 0x94D049BB133111EB, @mask)
    {bxor(z, z >>> 31) >>> 11, new(state)}
  end

  @spec random(t()) :: {float(), t()}
  def random(rng) do
    {numerator, rng} = next53(rng)
    {numerator / (1 <<< 53), rng}
  end

  @spec shuffle(t(), list()) :: {list(), t()}
  def shuffle(rng, items) when is_list(items) do
    if length(items) < 2 do
      {items, rng}
    else
      {items, rng} =
        Enum.reduce((length(items) - 1)..1//-1, {List.to_tuple(items), rng}, fn i, {items, rng} ->
          {value, rng} = random(rng)
          j = trunc(value * (i + 1))
          a = elem(items, i)
          b = elem(items, j)
          {items |> put_elem(i, b) |> put_elem(j, a), rng}
        end)

      {Tuple.to_list(items), rng}
    end
  end
end
