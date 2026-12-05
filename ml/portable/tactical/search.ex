defmodule SpireML.Tactical.Search do
  @moduledoc """
  Single-player PUCT over public observations with root sampling.

  Each simulation samples one hidden order and one engine chance stream.
  Different outcomes of an action reach different public observation nodes.
  The edge averages returns across those outcomes. Nodes never use the
  sampled state or RNG as their key.
  """

  alias Spire.RNG
  alias SpireML.Tactical.{Belief, Position}

  def run(combat, deck, rng, guide, options) do
    root = Keyword.get_lazy(options, :root_frame, fn -> Position.observe(combat) end)
    belief = Belief.prepare(combat, root.observation, deck, options)
    budget = Keyword.fetch!(options, :simulations)
    depth = Keyword.fetch!(options, :depth)
    exploration = Keyword.get(options, :exploration, 1.4)

    unless budget > 0 and depth > 0 and root.actions != [] and not Position.terminal?(combat),
      do:
        raise(
          ArgumentError,
          "search requires a decision and positive simulation and depth limits"
        )

    {seed, rng} = RNG.next53(rng)
    %{policy: priors, value: value} = guide.(with_previews(combat, root))

    {priors, rng} =
      if Keyword.get(options, :root_noise, false),
        do: noisy_priors(priors, rng),
        else: {floor_priors(priors), rng}

    tree = %{root.observation => node(root.actions, priors, value, RNG.new(seed))}

    {tree, rng} =
      Enum.reduce(1..budget, {tree, rng}, fn _, {tree, rng} ->
        {seed, rng} = RNG.next53(rng)
        {sample, local_rng} = Belief.sample(combat, belief, RNG.new(seed))
        {tree, _value} = visit(sample, tree, guide, local_rng, depth, exploration)
        {tree, rng}
      end)

    edges = Map.fetch!(tree, root.observation).edges
    {best, _} = Enum.max_by(edges, fn {_, edge} -> {edge.visits, edge.total} end)
    visits_by_action = Map.new(edges, fn {action, edge} -> {action, edge.visits} end)
    visits = Enum.map(root.actions, &{&1, Map.fetch!(visits_by_action, &1)})

    {result(best, visits, budget), rng}
  end

  defp result(action, visits, budget),
    do: %{action: action, visits: visits, policy: Enum.map(visits, fn {_, n} -> n / budget end)}

  defp visit(%{phase: phase} = combat, tree, _guide, _rng, _depth, _exploration)
       when phase in [:won, :lost],
       do: {tree, outcome_value(combat)}

  defp visit(combat, tree, guide, rng, depth, exploration) do
    frame = Position.observe(combat)

    cond do
      frame.actions == [] ->
        {tree, outcome_value(combat)}

      depth == 0 ->
        %{value: value} = guide.(with_previews(combat, frame))
        {tree, value}

      current = Map.get(tree, frame.observation) ->
        first_play_value =
          if current.visits == 0, do: current.initial, else: current.total / current.visits

        {action, edge} =
          Enum.max_by(current.edges, fn {_action, edge} ->
            mean = if edge.visits == 0, do: first_play_value, else: edge.total / edge.visits

            mean +
              exploration * edge.prior * :math.sqrt(current.visits + 1) / (edge.visits + 1)
          end)

        {tree, value} =
          visit(Position.step(combat, action), tree, guide, rng, depth - 1, exploration)

        score = utility(value)
        edge = %{edge | visits: edge.visits + 1, total: edge.total + score}
        edges = List.keyreplace(current.edges, action, 0, {action, edge})
        current = %{edges: edges, visits: current.visits + 1, total: current.total + score}
        {Map.put(tree, frame.observation, current), value}

      true ->
        %{policy: priors, value: value} = guide.(with_previews(combat, frame))

        {Map.put(tree, frame.observation, node(frame.actions, floor_priors(priors), value, rng)),
         value}
    end
  end

  defp floor_priors(priors) do
    uniform = 0.1 / length(priors)
    Enum.map(priors, &(0.9 * &1 + uniform))
  end

  defp noisy_priors(priors, rng) do
    {samples, rng} =
      Enum.map_reduce(priors, rng, fn _, rng ->
        {draw, rng} = RNG.random(rng)
        {-:math.log(max(draw, 1.0e-12)), rng}
      end)

    total = Enum.sum(samples)
    {Enum.zip_with(priors, samples, &(0.75 * &1 + 0.25 * &2 / total)), rng}
  end

  defp node(actions, priors, value, rng) do
    edges =
      Enum.zip_with(actions, priors, fn action, prior ->
        {action, %{prior: prior, visits: 0, total: 0.0}}
      end)

    {edges, _} = RNG.shuffle(rng, edges)
    %{edges: edges, visits: 0, total: 0.0, initial: utility(value)}
  end

  defp with_previews(combat, frame) do
    Map.put_new_lazy(frame, :previews, fn -> Position.frame(combat, frame).previews end)
  end

  defp outcome_value(combat) do
    outcome = Position.outcome(combat)
    [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
  end

  defp utility([win, hp]), do: 0.8 * win + 0.2 * hp
end
