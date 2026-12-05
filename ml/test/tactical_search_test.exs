defmodule SpireML.TacticalSearchTest do
  use ExUnit.Case, async: true
  alias Spire.{Choices, ChooseCards, Program, Quantity, RNG, State}
  alias SpireML.Tactical.{Belief, Benchmark, Position, Search}

  test "a precomputed root preserves search results and RNG" do
    [game | _] = Benchmark.cases(:act_one, 8..8)
    frame = Position.frame(game.combat)
    opts = [simulations: 4, depth: 4]

    assert Search.run(game.combat, game.deck, game.rng, &flat_guide/1, opts) ==
             Search.run(
               game.combat,
               game.deck,
               game.rng,
               &flat_guide/1,
               [root_frame: frame] ++ opts
             )
  end

  test "root noise is seeded and favors the largest Dirichlet draw with a flat guide" do
    [game | _] = Benchmark.cases(:lethal, 1..1)
    actions = Position.observe(game.combat).actions
    opts = [simulations: 1, depth: 1]

    run = fn options ->
      Search.run(game.combat, game.deck, game.rng, &flat_guide/1, options ++ opts)
    end

    assert run.([]) == run.(root_noise: false)

    {_, rng} = RNG.next53(game.rng)
    {draws, rng} = Enum.map_reduce(actions, rng, fn _, rng -> RNG.random(rng) end)
    {_, expected_rng} = RNG.next53(rng)
    {expected, _} = Enum.min_by(Enum.zip(actions, draws), &elem(&1, 1))

    assert {%{action: ^expected}, ^expected_rng} = noisy = run.(root_noise: true)
    assert noisy == run.(root_noise: true)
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

    guide = &flat_guide/1
    opts = [simulations: 12, depth: 12]
    {result, _} = left = Search.run(combat, test_case.deck, test_case.rng, guide, opts)

    assert left ==
             Search.run(%{combat | state: changed}, test_case.deck, test_case.rng, guide, opts)

    assert result.action in Position.observe(combat).actions
    assert Enum.sum(Enum.map(result.visits, &elem(&1, 1))) == 12
    assert_in_delta Enum.sum(result.policy), 1.0, 1.0e-7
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

    assert Search.run(first, test_case.deck, test_case.rng, &flat_guide/1, search) ==
             Search.run(second, test_case.deck, test_case.rng, &flat_guide/1, search)
  end

  test "a depth cutoff uses the guide after selecting from the root model prior" do
    [game | _] = Benchmark.cases(:lethal, 1..1)
    combat = game.combat
    combat = put_in(combat.state.actors["enemy"].hp, 1)

    guide = fn frame ->
      assert length(frame.previews) == length(frame.actions)
      send(self(), {:guided, frame})

      %{
        policy: Enum.map(frame.actions, &if(&1 == :end_turn, do: 1.0, else: 0.0)),
        value: [0.5, 0.5]
      }
    end

    {result, _} = Search.run(combat, game.deck, game.rng, guide, simulations: 1, depth: 1)
    assert result.action == :end_turn
    assert {:end_turn, 1} in result.visits
    assert_received {:guided, %{observation: %{phase: :play}}}
    assert_received {:guided, %{observation: %{phase: :discard}}}
    refute_received {:guided, _}
  end

  test "a terminal leaf skips model evaluation" do
    [game | _] = Benchmark.cases(:lethal, 1..1)
    combat = game.combat
    combat = put_in(combat.state.actors["enemy"].hp, 1)

    root = Position.frame(combat)

    {attack, _} =
      Enum.find(Enum.zip(root.actions, root.previews), fn {_, preview} ->
        preview.outcome == :won
      end)

    guide = fn frame ->
      assert frame == root
      %{policy: Enum.map(frame.actions, &if(&1 == attack, do: 1.0, else: 0.0)), value: [0.0, 0.0]}
    end

    assert {%{action: ^attack}, _} =
             Search.run(combat, game.deck, game.rng, guide, simulations: 1, depth: 1)
  end

  defp flat_guide(frame) do
    %{policy: List.duplicate(1 / length(frame.actions), length(frame.actions)), value: [0.5, 0.5]}
  end
end
