defmodule SpireML.TacticalSearchTest do
  use ExUnit.Case, async: true
  alias Spire.{Combat, Effect, Program, Quantity, RNG, State}
  alias SpireML.Tactical.{Belief, Benchmark, Position, Search}

  test "samples preserve the known prefix and draw membership while varying chance" do
    [test_case | _] = Benchmark.cases(:lethal, 7..7)
    combat = test_case.combat
    zones = State.zones!(combat.state, combat.player)
    top = [List.last(zones.draw)]
    state = State.put_zones(combat.state, combat.player, %{zones | known_top: top})
    combat = %{combat | state: state}
    frame = Position.observe(combat)
    belief = Belief.prepare(combat, frame.observation, test_case.deck)

    {left, rng} = Belief.sample(combat, belief, RNG.new(42))
    {right, _} = Belief.sample(combat, belief, rng)
    assert Position.observe(left) == frame
    assert Position.observe(right) == frame
    refute left.state.rng == right.state.rng

    for sampled <- [left, right] do
      draw = State.zones!(sampled.state, combat.player).draw
      assert [List.last(draw)] == top
      assert Enum.sort(draw) == Enum.sort(zones.draw)
    end

    refute State.zones!(left.state, combat.player).draw ==
             State.zones!(right.state, combat.player).draw
  end

  test "seeded searches are invariant to the private RNG and actual draw order" do
    [test_case | _] = Benchmark.cases(:act_one, 8..8)
    combat = test_case.combat
    zones = State.zones!(combat.state, combat.player)

    changed =
      State.put_zones(%{combat.state | rng: RNG.new(123)}, combat.player, %{
        zones
        | draw: Enum.reverse(zones.draw)
      })

    for guide <- [
          :uniform,
          fn frame ->
            %{
              policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
              value: [0.5, 0.5]
            }
          end
        ] do
      opts = [simulations: 12, depth: 12]
      {result, _} = left = Search.run(combat, test_case.deck, test_case.rng, guide, opts)

      assert left ==
               Search.run(%{combat | state: changed}, test_case.deck, test_case.rng, guide, opts)

      assert result.action in Position.observe(combat).actions
      assert Enum.sum(Enum.map(result.visits, &elem(&1, 1))) == 12
      assert_in_delta Enum.sum(result.policy), 1.0, 1.0e-7
    end
  end

  test "uniform search discovers a lethal sequence that spends all energy on attacks" do
    test_case = Benchmark.cases(:lethal, 1..1) |> Enum.find(&(&1.variant == 1))

    policy = fn combat, rng ->
      {result, rng} = Search.run(combat, test_case.deck, rng, :uniform, simulations: 80, depth: 8)
      {result.action, rng}
    end

    assert Benchmark.play(test_case, policy, 10).success
  end

  test "an exact within-turn win takes priority over the root Block prior" do
    for test_case <- Benchmark.cases(:lethal, 1..2) do
      policy = fn combat, rng ->
        {result, next_rng} =
          Search.run(combat, test_case.deck, rng, :uniform,
            simulations: 1,
            depth: 2,
            prove_lethal: true,
            root_preview_weight: 0.75
          )

        assert result.proven
        assert rng == next_rng
        {result.action, next_rng}
      end

      assert Benchmark.play(test_case, policy, 10).success
    end
  end

  test "the root preview credits only HP loss that Block actually prevents" do
    [test_case | _] = Benchmark.cases(:tradeoff, 1..1)
    combat = test_case.combat

    loses_hp =
      Program.sequence([Effect.lose_hp(combat.player, Quantity.literal(:hp, 1))])

    bypass =
      Combat.new(
        combat.state,
        combat.catalog,
        combat.player,
        combat.enemy_order,
        %{"enemy" => loses_hp},
        phase: :play,
        turn: 1
      )

    opts = [simulations: 1, depth: 2, root_preview_weight: 1.0]
    {blocked, _} = Search.run(combat, test_case.deck, test_case.rng, :uniform, opts)
    {unblocked, _} = Search.run(bypass, test_case.deck, test_case.rng, :uniform, opts)

    assert {:play, defend} = blocked.action
    assert combat.catalog.copies[defend.copy] == "BGDefend_R+"
    assert {:play, strike} = unblocked.action
    assert combat.catalog.copies[strike.copy] == "BGStrike_R+"
  end
end
