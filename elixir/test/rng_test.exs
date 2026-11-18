defmodule Spire.RNGTest do
  use ExUnit.Case, async: true
  alias Spire.RNG
  @fixtures __DIR__ |> Path.join("fixtures/rng.json") |> File.read!() |> :json.decode()

  test "all reference draws match exact numerator and next state, including wrapped seeds" do
    for example <- @fixtures["cases"] do
      Enum.reduce(example["draws"], RNG.new(example["seed"]), fn expected, rng ->
        {numerator, next} = RNG.next53(rng)
        assert numerator == expected["numerator"]
        assert next.state == expected["state"]
        {value, ^next} = RNG.random(rng)
        assert value >= 0.0 and value < 1.0
        assert value == numerator / 9_007_199_254_740_992
        next
      end)
    end
  end

  test "Fisher-Yates matches Python permutations and stream consumption" do
    for example <- @fixtures["cases"], expected <- example["shuffles"] do
      items = if expected["size"] == 0, do: [], else: Enum.to_list(0..(expected["size"] - 1))
      {shuffled, rng} = RNG.shuffle(RNG.new(example["seed"]), items)
      assert shuffled == expected["items"]
      assert rng.state == expected["state"]
    end
  end

  test "independent tasks reproduce the same stream without process-global RNG" do
    rng = RNG.new(42)
    expected = RNG.shuffle(rng, Enum.to_list(1..100))
    tasks = for _ <- 1..8, do: Task.async(fn -> RNG.shuffle(rng, Enum.to_list(1..100)) end)
    assert Enum.all?(Task.await_many(tasks), &(&1 == expected))
    assert rng == RNG.new(42)
  end
end
