defmodule Spire.EnemyPoolTest do
  use ExUnit.Case, async: true
  alias Spire.{EnemyPool, RNG}

  test "shared slots consume each variant once and only then reshuffle the pool" do
    main = EnemyPool.new("summons", ["first", "second", "third"])
    unrelated = EnemyPool.new("other", ["only"])
    initial = RNG.new(81)
    {expected, once} = RNG.shuffle(initial, main.variants)
    {expected_refill, twice} = RNG.shuffle(once, main.variants)
    {[first, second, third], after_first} = {expected, once}

    assert {^first, pool_state, ^after_first} = EnemyPool.draw(main, %{}, initial)
    assert {"only", pool_state, ^after_first} = EnemyPool.draw(unrelated, pool_state, after_first)
    assert {^second, pool_state, ^after_first} = EnemyPool.draw(main, pool_state, after_first)
    assert {^third, pool_state, ^after_first} = EnemyPool.draw(main, pool_state, after_first)

    assert {hd(expected_refill), %{"summons" => tl(expected_refill), "other" => []}, twice} ==
             EnemyPool.draw(main, pool_state, after_first)
  end
end
