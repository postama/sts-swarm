defmodule SpireML.Tactical.Search do
  @moduledoc """
  Single-player PUCT over public observations with root sampling.

  Each simulation samples one hidden order and one engine chance stream.
  Different outcomes of an action reach different public observation nodes.
  The edge averages returns across those outcomes. Nodes never use the
  sampled state or RNG as their key.
  """

  alias Spire.{Combat, RNG, State}
  alias SpireML.Tactical.{Baseline, Belief, Lethal, Position}
  alias SpireTactical.Timing

  def run(combat, deck, rng, guide, options) do
    root = Keyword.get_lazy(options, :root_frame, fn -> Position.observe(combat) end)
    belief = Belief.prepare(combat, root.observation, deck, options)
    budget = Keyword.fetch!(options, :simulations)
    depth = Keyword.fetch!(options, :depth)
    exploration = Keyword.get(options, :exploration, 1.4)
    preview_weight = Keyword.get(options, :root_preview_weight, 0.0)

    unless budget > 0 and depth > 0 and root.actions != [] and not Position.terminal?(combat),
      do:
        raise(
          ArgumentError,
          "search requires a decision and positive simulation and depth limits"
        )

    prove_lethal = Keyword.get(options, :prove_lethal, false)

    root =
      if (preview_weight > 0 or prove_lethal) and not Map.has_key?(root, :previews),
        do: Position.frame(combat, root),
        else: root

    case prove_lethal &&
           Timing.measure({:rules_ms, :lethal_find_ms}, fn -> Lethal.find(combat, root) end) do
      action when action in [nil, false] ->
        simulate(combat, root, belief, rng, guide, budget, depth, exploration, preview_weight)

      action ->
        visits = Enum.map(root.actions, &{&1, 0})
        policy = Enum.map(root.actions, &if(&1 == action, do: 1.0, else: 0.0))
        {%{action: action, visits: visits, policy: policy, proven: true}, rng}
    end
  end

  defp simulate(combat, root, belief, rng, guide, budget, depth, exploration, preview_weight) do
    {seed, rng} = RNG.next53(rng)
    {priors, value} = evaluate(combat, root, guide, RNG.new(seed), 0)
    priors = preview_priors(root, priors, preview_weight)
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

  defp preview_priors(_frame, priors, weight) when weight == 0, do: priors

  defp preview_priors(frame, priors, weight) do
    if Enum.any?(frame.previews, &is_number(get_in(&1, [:enemy_turn, :incoming_hp_loss]))) do
      scores =
        Enum.zip_with(frame.previews, Baseline.scores(frame, 0, 0), fn preview, score ->
          score + 2.5 * (get_in(preview, [:enemy_turn, :prevented_hp_loss]) || 0)
        end)

      max_score = Enum.max(scores)
      weights = Enum.map(scores, &:math.exp(2.0 * (&1 - max_score)))
      sum = Enum.sum(weights)
      Enum.zip_with(priors, weights, &((1.0 - weight) * &1 + weight * &2 / sum))
    else
      priors
    end
  end

  defp visit(%{phase: phase} = combat, tree, _guide, _rng, _depth, _exploration)
       when phase in [:won, :lost],
       do: {tree, outcome_value(combat)}

  defp visit(combat, tree, guide, rng, depth, exploration) do
    frame = Position.observe(combat)

    cond do
      frame.actions == [] ->
        {tree, estimate(combat)}

      depth == 0 ->
        {_, value} = evaluate(combat, frame, guide, rng, depth)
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
        {priors, value} = evaluate(combat, frame, guide, rng, depth)
        {Map.put(tree, frame.observation, node(frame.actions, priors, value, rng)), value}
    end
  end

  defp node(actions, priors, value, rng) do
    uniform = 0.1 / length(actions)

    edges =
      Enum.zip_with(actions, priors, fn action, prior ->
        {action, %{prior: 0.9 * prior + uniform, visits: 0, total: 0.0}}
      end)

    {edges, _} = RNG.shuffle(rng, edges)
    %{edges: edges, visits: 0, total: 0.0, initial: utility(value)}
  end

  defp evaluate(combat, frame, :uniform, rng, depth) do
    priors = List.duplicate(1 / length(frame.actions), length(frame.actions))
    {priors, rollout_value(combat, rng, depth)}
  end

  defp evaluate(combat, frame, {:uniform, weight}, _rng, _depth) when weight == 0 do
    priors = List.duplicate(1 / length(frame.actions), length(frame.actions))
    {priors, estimate(combat)}
  end

  defp evaluate(combat, frame, {:uniform, weight}, rng, depth) do
    priors = List.duplicate(1 / length(frame.actions), length(frame.actions))
    {priors, blend(estimate(combat), rollout_value(combat, rng, depth), weight)}
  end

  defp evaluate(combat, frame, {:rollout, guide, weight}, rng, depth) do
    {priors, prediction} = evaluate(combat, frame, guide, rng, depth)
    {priors, blend(prediction, rollout_value(combat, rng, depth), weight)}
  end

  defp evaluate(combat, frame, guide, _rng, _depth) do
    frame = Map.put_new_lazy(frame, :previews, fn -> Position.frame(combat, frame).previews end)
    %{policy: policy, value: value} = guide.(frame)
    {policy, value}
  end

  defp rollout_value(combat, rng, depth) do
    Timing.measure({:rules_ms, :random_rollout_ms}, fn -> random_rollout(combat, rng, depth) end)
  end

  defp blend(prediction, rollout, weight),
    do: Enum.zip_with(prediction, rollout, &((1.0 - weight) * &1 + weight * &2))

  defp random_rollout(%{phase: phase} = combat, _rng, _remaining) when phase in [:won, :lost],
    do: outcome_value(combat)

  defp random_rollout(combat, _, 0), do: estimate(combat)

  defp random_rollout(combat, rng, remaining) do
    case Combat.legal_actions(combat) do
      [] ->
        estimate(combat)

      actions ->
        {draw, rng} = RNG.random(rng)
        action = Enum.at(Enum.sort(actions), trunc(draw * length(actions)))
        {next, _trace} = Combat.step(combat, action)
        random_rollout(next, rng, remaining - 1)
    end
  end

  defp estimate(combat) do
    %{hp_fraction: hp} = Position.outcome(combat)

    {enemy_hp, enemy_max_hp} =
      Enum.reduce(combat.enemy_order, {0, 0}, fn id, {current, maximum} ->
        enemy = State.actor!(combat.state, id)
        {current + enemy.hp, maximum + enemy.max_hp}
      end)

    progress = 1.0 - enemy_hp / max(enemy_max_hp, 1)
    [0.5 * (progress + hp), hp * (0.35 + 0.65 * progress)]
  end

  defp outcome_value(combat) do
    outcome = Position.outcome(combat)
    [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
  end

  defp utility([win, hp]), do: 0.8 * win + 0.2 * hp
end
