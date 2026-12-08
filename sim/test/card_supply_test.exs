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

  test "64 actual source acquisitions retain raw unlimited gains beside clarified physical shortages" do
    assert length(@fixtures["cases"]) == 64
    assert Enum.any?(@fixtures["cases"], &(&1["python_draw"] != &1["draw"]))

    for ex <- @fixtures["cases"] do
      {state, catalog} = initial(ex["available"], ex["draw_size"])
      state = %{state | rng: Spire.RNG.new(ex["seed"])}
      rule = CardSupply.new("p", Dazed.base(), Quantity.literal(:count, ex["amount"]))
      {done, trace} = Program.run(state, rule, catalog: catalog)
      zones = State.zones!(done, "p")
      assert Enum.map(zones.draw, &Catalog.card!(catalog, done, &1).key) == ex["draw"]
      assert length(zones.supply) == ex["available"] - ex["gained"]
      assert done.rng.state == ex["rng_state"]
      [result] = trace
      assert result.count == Quantity.mechanics(Quantity.literal(:count, ex["gained"]))
      assert result.requested == Quantity.mechanics(Quantity.literal(:count, ex["amount"]))

      assert result.shortfall ==
               Quantity.mechanics(Quantity.literal(:count, ex["amount"] - ex["gained"]))

      assert done.card_instances == %{}
      assert done.card_history == []
      assert Spire.TurnStats.get(done, "p").cards_played == 0
      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

      assert Program.preview(state, rule, catalog: catalog) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Enum.take(Enum.reverse(zones.draw), ex["gained"]) ==
               Enum.take(zones.known_top, ex["gained"])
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

  test "partial and empty gains continue subsequent printed effects without creating copies" do
    for available <- [0, 1] do
      {state, catalog} = initial(available)

      rule =
        Program.sequence([
          CardSupply.new("p", Dazed.base(), Quantity.literal(:count, 2)),
          Effect.gain_energy("p", Quantity.literal(:energy, 1))
        ])

      {done, trace} = Program.run(state, rule, catalog: catalog)
      assert length(State.zones!(done, "p").draw) == available
      assert State.zones!(done, "p").supply == []
      assert State.actor!(done, "p").energy == 1
      assert done.card_instances == %{}
      assert done.rng == state.rng

      assert Program.preview(state, rule, catalog: catalog) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "a Daze acquired during an enemy action exhausts without a player card play" do
    daze = Dazed.base()
    catalog = Catalog.new([daze], %{"copy" => daze.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(supply: ["copy"]))

    count = Quantity.literal(:count, 1)

    pattern =
      Spire.EnemyPattern.new(
        script: [
          Spire.EnemyMove.new(CardSupply.new("p", daze, count)),
          Spire.EnemyMove.new(Program.sequence([]))
        ]
      )

    combat = Spire.Combat.new(state, catalog, "p", ["e"], %{"e" => pattern}, hand_size: 1)
    {started, _} = Spire.Combat.start(combat)
    {drawn, _} = Spire.Combat.step(started, :end_turn)
    assert State.zones!(drawn.state, "p").hand == ["copy"]
    {waiting, _} = Spire.Combat.step(drawn, :end_turn)
    [reaction] = Spire.Combat.legal_actions(waiting)
    assert {:reaction, _} = reaction
    {exhausted, _} = Spire.Combat.step(waiting, reaction)
    assert State.zones!(exhausted.state, "p") == Zones.new(supply: ["copy"])
    assert Codec.decode_combat(Codec.encode_combat(exhausted)) == exhausted
  end
end
