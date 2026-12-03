defmodule SpireML.Tactical.Search do
  @moduledoc """
  Single-player PUCT over public observations with root sampling.

  Each simulation samples one hidden order and one engine chance stream.
  Different outcomes of an action reach different public observation nodes.
  The edge averages returns across those outcomes. Nodes never use the
  sampled state or RNG as their key.
  """

  alias Spire.RNG
  alias SpireML.Tactical.{Baseline, Belief, Position}

  def run(combat, deck, rng, guide, options) do
    root = Position.observe(combat)
    belief = Belief.prepare(combat, root.observation, deck)
    budget = Keyword.fetch!(options, :simulations)
    depth = Keyword.fetch!(options, :depth)
    exploration = Keyword.get(options, :exploration, 1.4)

    unless budget > 0 and depth > 0 and root.actions != [] and not Position.terminal?(combat),
      do:
        raise(
          ArgumentError,
          "search requires a decision and positive simulation and depth limits"
        )

    {priors, _} = evaluate(combat, root, guide, rng, 0)
    tree = %{root.observation => node(root.actions, priors)}

    {tree, rng} =
      Enum.reduce(1..budget, {tree, rng}, fn _, {tree, rng} ->
        {seed, rng} = RNG.next53(rng)
        {sample, local_rng} = Belief.sample(combat, belief, RNG.new(seed))
        {tree, _value} = visit(sample, tree, guide, local_rng, depth, exploration)
        {tree, rng}
      end)

    visits =
      for {action, edge} <- Map.fetch!(tree, root.observation).edges,
          do: {action, edge.visits}

    {best, _} = Enum.max_by(visits, &elem(&1, 1))
    {%{action: best, visits: visits, policy: Enum.map(visits, fn {_, n} -> n / budget end)}, rng}
  end

  defp visit(combat, tree, guide, rng, depth, exploration) do
    frame = Position.observe(combat)

    cond do
      Position.terminal?(combat) or frame.actions == [] ->
        {tree, outcome_value(combat)}

      depth == 0 ->
        {_, value} = evaluate(combat, frame, guide, rng, depth)
        {tree, value}

      current = Map.get(tree, frame.observation) ->
        parent_mean = current.total / max(current.visits, 1)

        {action, edge} =
          Enum.max_by(current.edges, fn {_action, edge} ->
            mean = if edge.visits == 0, do: parent_mean, else: edge.total / edge.visits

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
        {priors, value} = evaluate(combat, frame, guide, rng, depth)
        {Map.put(tree, frame.observation, node(frame.actions, priors)), value}
    end
  end

  defp node(actions, priors) do
    edges =
      Enum.zip_with(actions, priors, fn action, prior ->
        {action, %{prior: prior, visits: 0, total: 0.0}}
      end)

    %{edges: edges, visits: 0, total: 0.0}
  end

  defp evaluate(combat, frame, :uniform, rng, depth) do
    priors = List.duplicate(1 / length(frame.actions), length(frame.actions))
    {priors, random_rollout(combat, rng, depth)}
  end

  defp evaluate(combat, _frame, guide, _rng, _depth) do
    %{policy: policy, value: value} = guide.(Position.frame(combat))
    {policy, value}
  end

  defp random_rollout(combat, _, 0), do: outcome_value(combat)

  defp random_rollout(combat, rng, remaining) do
    if Position.terminal?(combat) or Position.observe(combat).actions == [] do
      outcome_value(combat)
    else
      {action, rng} = Baseline.random(combat, rng)
      random_rollout(Position.step(combat, action), rng, remaining - 1)
    end
  end

  defp outcome_value(combat) do
    outcome = Position.outcome(combat)
    [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
  end

  defp utility([win, hp]), do: 0.8 * win + 0.2 * hp
end
