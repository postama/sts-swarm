defmodule SpireML.StrategicPolicyTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, RNG, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.Cards
  alias Spire.RunMap.Room
  alias SpireML.Strategic.{Policy, Runner}

  test "a seeded draw above the Float32 policy sum still samples a positive weight" do
    weights = [0.25, 0.7499999403953552, 0.0, 0.0]
    rng = RNG.new(0x31628AF67B2131AB)
    {draw, next_rng} = RNG.random(rng)

    assert draw > Enum.sum(weights)
    assert Policy.sample(weights, rng) == {1, next_rng}
  end

  test "heuristic prefers removing a Curse to removing a non-Curse" do
    frame =
      %{"strike" => "BGStrike_R", "injury" => "BGInjury"}
      |> merchant([], 3)
      |> Runner.frame()

    assert {:shop, {:shop_remove, "strike"}} in frame.actions
    assert choose(frame) == {:shop, {:shop_remove, "injury"}}
  end

  test "heuristic buys an attack at 14 cards and skips it at 15" do
    copies = Map.new(1..15, &{"strike-#{&1}", "BGStrike_R"})
    stock = [Cards.fetch!("BGAnger")]
    full = copies |> merchant(stock, 2) |> Runner.frame()
    smaller = copies |> Map.delete("strike-15") |> merchant(stock, 2) |> Runner.frame()

    purchase = {:shop, {:buy_shop_item, 0}}
    assert purchase in full.actions
    assert choose(smaller) == purchase
    assert choose(full) == {:shop, :close_shop}
  end

  defp merchant(copies, stock, gold) do
    cards = copies |> Map.values() |> Enum.uniq() |> Enum.map(&Cards.fetch!/1)
    catalog = Catalog.new(cards, copies)
    state = State.new(%{"player" => Actor.new(:player, 12, 12, gold: gold)})
    items = RunItems.new(state, "player", catalog, Map.keys(copies))
    items = %{items | decks: %{normal: stock}}
    map = RunMap.new([%Room{key: "shop", row: 0, kind: :shop}], [], "shop")

    items |> Run.new(%{exordium: map}) |> Run.step({:enter_room, "shop"})
  end

  defp choose(frame) do
    {index, 1.0, _rng} = Policy.choose(:heuristic, frame, RNG.new(42))
    Enum.fetch!(frame.actions, index)
  end
end
