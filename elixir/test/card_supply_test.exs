defmodule Spire.CardSupplyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardMove,
    CardSupply,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Dazed
  @fixtures __DIR__ |> Path.join("fixtures/card_supply.json") |> File.read!() |> :json.decode()

  defp initial(available, draw_size \\ 0) do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    supply = for n <- 1..available//1, available > 0, do: "daze#{n}"
    draw = for n <- 1..draw_size//1, draw_size > 0, do: "old#{n}"

    catalog =
      Catalog.new(
        [Dazed.base(), idle],
        Map.merge(Map.new(supply, &{&1, "BGDazed"}), Map.new(draw, &{&1, "idle"}))
      )

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(draw: draw, supply: supply))
      |> State.put_zones("q", Zones.new())

    {state, catalog}
  end

  test "28 actual source acquisitions compare sufficient-supply draw contents, order and RNG" do
    assert length(@fixtures["cases"]) == 28

    for ex <- @fixtures["cases"] do
      {state, catalog} = initial(ex["available"], ex["draw_size"])
      state = %{state | rng: Spire.RNG.new(ex["seed"])}
      rule = CardSupply.new("p", Dazed.base(), Quantity.literal(:count, ex["amount"]))
      {done, trace} = Program.run(state, rule, catalog: catalog)
      zones = State.zones!(done, "p")
      assert Enum.map(zones.draw, &Catalog.card!(catalog, done, &1).key) == ex["draw"]
      assert length(zones.supply) == ex["available"] - ex["amount"]
      assert done.rng.state == ex["rng_state"]
      assert done.card_instances == %{}
      assert done.card_history == []
      assert Spire.TurnStats.get(done, "p").cards_played == 0
      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

      assert Program.preview(state, rule, catalog: catalog) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Enum.take(Enum.reverse(zones.draw), ex["amount"]) ==
               Enum.take(zones.known_top, ex["amount"])
    end
  end

  test "returned Dazes are reused across players without creating new physical copies" do
    {state, catalog} = initial(1)

    gain =
      CardSupply.new("q", %{Dazed.base() | key: "renamed-template"}, Quantity.literal(:count, 1))

    done =
      Enum.reduce(1..20, state, fn _, current ->
        {gained, _} = Program.run(current, gain, catalog: catalog)
        assert State.zones!(gained, "p").supply == []
        assert State.zones!(gained, "q").draw == ["daze1"]

        {drawn, _} =
          Program.run(gained, Effect.draw("q", Quantity.literal(:count, 1)), catalog: catalog)

        {exhausted, _} =
          Program.run(drawn, CardMove.new("q", "daze1", :hand, :exhaust), catalog: catalog)

        assert State.zones!(exhausted, "q").supply == ["daze1"]
        assert exhausted.card_instances == %{}
        exhausted
      end)

    assert map_size(catalog.copies) == 1
    assert done.rng == state.rng
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "shortage is explicitly unresolved and cannot silently create or partially gain cards" do
    for available <- [0, 1] do
      {state, catalog} = initial(available)
      rule = CardSupply.new("p", Dazed.base(), Quantity.literal(:count, 2))

      assert_raise ArgumentError,
                   ~r/unresolved written rule: insufficient physical card supply/,
                   fn ->
                     Program.run(state, rule, catalog: catalog)
                   end

      assert State.zones!(state, "p").draw == []
      assert length(State.zones!(state, "p").supply) == available
    end
  end
end
