defmodule Spire.CardCostGrantTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    CardCostGrant,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    State,
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/hand_cost_grants.json")
            |> File.read!()
            |> :json.decode()
  @kinds %{"attack" => :attack, "skill" => :skill, "power" => :power}

  defp state(zones, energy \\ 0, miracles \\ 0),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: energy, miracles: miracles),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", zones)

  test "36 Python cases cover each typed card, fixed/X cost and available payment" do
    assert length(@fixtures["cases"]) == 36

    for ex <- @fixtures["cases"] do
      cost = if ex["cost"] == -1, do: CardCost.x(), else: Quantity.literal(:energy, ex["cost"])

      body =
        if ex["cost"] == -1,
          do: Effect.gain_block("p", Quantity.as(:block, Quantity.played_card(:x_energy))),
          else: Program.sequence([])

      card = Card.new("probe", cost, Map.fetch!(@kinds, ex["kind"]), body)
      catalog = Catalog.new([card], %{"probe" => "probe"})
      initial = state(Zones.new(hand: ["probe"]), ex["energy"], ex["miracles"])
      {ready, _} = Program.run(initial, CardCostGrant.hand("p"))
      assert State.zones!(ready, "p").free_grants == ["probe"]

      actions =
        Enum.map(
          ex["outcomes"],
          &Action.play_card("probe", nil, if(&1["x"] == :null, do: nil, else: &1["x"]))
        )

      assert CardPlay.legal_actions(ready, catalog, "p") == actions

      for {action, expected} <- Enum.zip(actions, ex["outcomes"]) do
        {done, trace} =
          CardPlay.play(Codec.decode_state(Codec.encode_state(ready)), catalog, "p", action)

        p = State.actor!(done, "p")
        z = State.zones!(done, "p")
        result = expected["after"]

        assert {p.energy, p.miracles, p.block} ==
                 {result["energy"], result["miracles"], result["block"]}

        assert {z.hand, z.discard, z.exhaust, z.powers} ==
                 {result["hand"], result["discard"], result["exhaust"], result["powers"]}

        assert z.free_grants == []

        assert CardPlay.preview(ready, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }
      end
    end
  end

  test "hand grants snapshot current physical copies; later hidden draws get no discount" do
    card = Card.new("costly", Quantity.literal(:energy, 4), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"a" => "costly", "b" => "costly", "c" => "costly"})
    initial = state(Zones.new(hand: ["a", "b"], draw: ["c"]))

    rule =
      Program.sequence([CardCostGrant.hand("p"), Effect.draw("p", Quantity.literal(:count, 1))])

    preview = Program.preview(initial, rule, catalog: catalog)
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].free_grants == ["a", "b"]
    assert preview.observation.zones["p"].hand == ["a", "b"]
    {ready, _} = Program.run(initial, rule, catalog: catalog)

    assert CardPlay.legal_actions(ready, catalog, "p") == [
             Action.play_card("a"),
             Action.play_card("b")
           ]

    {played, _} = CardPlay.play(ready, catalog, "p", Action.play_card("a"))
    assert State.zones!(played, "p").free_grants == ["b"]
    {discarded, _} = CardMove.resolve(played, CardMove.new("p", "b", :hand, :discard))
    {recovered, _} = CardMove.resolve(discarded, CardMove.new("p", "b", :discard, :hand))
    assert State.zones!(recovered, "p").free_grants == []
    assert CardPlay.legal_actions(recovered, catalog, "p") == []
    assert State.zones!(initial, "p").free_grants == []
  end

  test "single-copy bindings do not discount identical neighbors and end-turn expiry clears retained copies" do
    card =
      Card.new("costly", Quantity.literal(:energy, 4), :skill, Program.sequence([]), retain: true)

    catalog = Catalog.new([card], %{"a" => "costly", "b" => "costly"})
    initial = state(Zones.new(hand: ["a", "b"]))

    grant =
      CardCostGrant.new("p", CardRef.relative(:chosen))
      |> CardCostGrant.bind_targets(%{chosen_card: "a"})

    {ready, _} = Program.run(initial, grant)
    assert CardPlay.legal_actions(ready, catalog, "p") == [Action.play_card("a")]
    ready = %{ready | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(ready, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {done, _} = Combat.step(combat, :end_turn)
    assert done.turn == 2
    assert State.zones!(done.state, "p").retained == ["a", "b"]
    assert State.zones!(done.state, "p").free_grants == []
    refute {:play, Action.play_card("a")} in Combat.legal_actions(done)
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end

  test "strict markers and worker rules reject stale copies, duplicate grants and altered lifetime" do
    initial = state(Zones.new(hand: ["a"]))

    for rule <- [CardCostGrant.hand("p"), CardCostGrant.new("p", "a")] do
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
      encoded = :json.decode(Codec.encode_rule(rule))
      wrong = put_in(encoded, ["payload", "expires"], "forever")

      assert_raise ArgumentError, fn ->
        Codec.decode_rule(:json.encode(wrong) |> IO.iodata_to_binary())
      end
    end

    assert_raise ArgumentError, fn -> Program.run(initial, CardCostGrant.new("p", "absent")) end
    assert_raise ArgumentError, fn -> Zones.new(hand: ["a"], free_grants: ["a", "a"]) end
    assert_raise ArgumentError, fn -> Zones.new(hand: ["a"], free_grants: ["b"]) end
  end
end
