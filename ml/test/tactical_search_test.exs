defmodule SpireML.TacticalSearchTest do
  use ExUnit.Case, async: true
  alias Spire.{Choices, ChooseCards, Combat, Effect, Program, Quantity, RNG, State}
  alias SpireML.Tactical.{Belief, Benchmark, Position, Search}

  test "a precomputed root preserves search results and RNG" do
    [game | _] = Benchmark.cases(:act_one, 8..8)
    frame = Position.frame(game.combat)
    opts = [simulations: 4, depth: 4, root_preview_weight: 0.75, prove_lethal: true]

    assert Search.run(game.combat, game.deck, game.rng, :uniform, opts) ==
             Search.run(game.combat, game.deck, game.rng, :uniform, [root_frame: frame] ++ opts)
  end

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
          {:uniform, 0.0},
          {:uniform, 0.3},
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

  test "sampled discard orders keep pending choices valid" do
    [test_case | _] = Benchmark.cases(:act_one, 8..8)
    combat = test_case.combat
    zones = State.zones!(combat.state, combat.player)
    {discard, draw} = Enum.split(zones.draw, 3)
    state = State.put_zones(combat.state, combat.player, %{zones | draw: draw, discard: discard})
    one = Quantity.literal(:count, 1)
    spec = ChooseCards.new(combat.player, :discard, one, one, Program.sequence([]))
    {state, _} = Choices.suspend(state, spec)
    combat = %{combat | state: state}
    frame = Position.observe(combat)
    belief = Belief.prepare(combat, frame.observation, test_case.deck)

    samples =
      for seed <- 1..4 do
        {sample, _} = Belief.sample(combat, belief, RNG.new(seed))
        assert Position.observe(sample) == frame
        assert Choices.validate_state!(sample.state) == sample.state
        State.zones!(sample.state, combat.player).discard
      end

    assert Enum.any?(samples, &(&1 != discard))
  end

  test "run search samples concealed potions from a public pool independently of the live deck" do
    [test_case | _] = Benchmark.cases(:act_one, 8..8)
    [owned, a, b, c | _] = pool = Spire.Content.BoardGame.Potions.shuffled_deck(0)
    inventory = Spire.PotionInventory.new([owned])
    combat = test_case.combat
    state = Spire.PotionInventory.put(combat.state, combat.player, inventory)
    first = %{combat | state: %{state | potion_deck: [a, b]}}
    second = %{combat | state: %{state | potion_deck: [c, a]}}
    observation = Position.observe(first).observation

    assert Position.observe(second).observation == observation

    assert_raise ArgumentError, ~r/concealed potions/, fn ->
      Belief.prepare(first, observation, test_case.deck)
    end

    options = [potion_pool: pool]
    belief = Belief.prepare(first, observation, test_case.deck, options)
    assert belief == Belief.prepare(second, observation, test_case.deck, options)
    {sampled, _} = Belief.sample(first, belief, RNG.new(51))
    assert length(sampled.state.potion_deck) == 2
    assert elem(belief.potions, 0) == List.delete(pool, owned)
    assert Position.observe(sampled).observation == observation

    search = options ++ [simulations: 2, depth: 3]

    assert Search.run(first, test_case.deck, test_case.rng, :uniform, search) ==
             Search.run(second, test_case.deck, test_case.rng, :uniform, search)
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
