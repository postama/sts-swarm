defmodule SpireSwarm.Tactical do
  @moduledoc """
  Runs seeded combat using policy/value predictions supplied by the caller.
  Search uses sampled public beliefs and keeps the real gameplay RNG separate.
  """

  alias Spire.{Codec, RNG}
  alias SpireSwarm.{Experience, Rollout, Tensor}
  alias SpireML.Tactical.{Position, Search, Trajectory}
  alias SpireTactical.{Features, Timing}

  def experience_limit, do: 120

  def run(combat, deck, rng, predict, options) do
    limit = Keyword.fetch!(options, :limit)

    {combat, decisions} = play(combat, deck, rng, predict, options, limit, 0)

    combat
    |> Position.outcome()
    |> Map.merge(%{
      decisions: decisions,
      phase: combat.phase,
      truncated: not Position.terminal?(combat),
      combat_sha256:
        :crypto.hash(:sha256, Codec.encode_combat(combat)) |> Base.encode16(case: :lower)
    })
  end

  def experience(seed, predict, options) do
    game = Rollout.tactical_case(seed, Keyword.get(options, :ascension, 0))

    game
    |> Trajectory.collect(predict, options, Keyword.fetch!(options, :limit))
    |> encode_episode(seed)
  end

  def trace(game, seed, predict, options, captured, advance) do
    {result, combat, captured} =
      Trajectory.collect_with_steps(
        game,
        predict,
        options,
        Keyword.fetch!(options, :limit),
        captured,
        advance
      )

    {encode_episode(result, seed), combat, captured}
  end

  defp encode_episode({:ok, decisions, outcome}, seed) do
    frames =
      Enum.map(decisions, fn %{frame: frame, policy: policy, selected: selected} ->
        {prepare(frame), policy, selected}
      end)

    Experience.episode(seed, outcome, frames)
  end

  defp encode_episode({:truncated, selected, outcome}, seed),
    do: Experience.truncated(seed, outcome.hp, selected)

  def options(%{"search" => config}, simulations, limit) do
    [
      simulations: simulations,
      limit: limit,
      depth: config["depth"],
      exploration: Map.get(config, "exploration", 1.4)
    ]
  end

  def prepare(%{observation: observation, actions: actions, previews: previews}) do
    Features.prepare_tactical_frame(observation, actions, previews)
  end

  def decode_case(%{"initial_combat" => combat, "deck" => deck, "search_seed" => seed}),
    do: {Codec.decode_combat(combat), deck, RNG.new(seed)}

  defp play(combat, _, _, _, _, 0, decisions), do: {combat, decisions}

  defp play(combat, deck, rng, guide, options, left, decisions) do
    if Position.terminal?(combat) do
      {combat, decisions}
    else
      case Position.observe(combat) do
        %{actions: []} ->
          {combat, decisions}

        frame ->
          {action, rng} = choose(combat, frame, deck, rng, guide, options)
          next = Position.step(combat, action)
          play(next, deck, rng, guide, options, left - 1, decisions + 1)
      end
    end
  end

  defp choose(combat, frame, deck, rng, guide, options) do
    case {options[:simulations], frame.actions} do
      {0, actions} ->
        %{policy: scores} = guide.(Position.frame(combat, frame))
        best = Enum.max(scores)
        ties = for {action, score} <- Enum.zip(actions, scores), score == best, do: action

        case ties do
          [action] -> {action, rng}
          _ -> rng |> RNG.shuffle(ties) |> then(fn {[action | _], rng} -> {action, rng} end)
        end

      {_, [action]} ->
        {action, rng}

      {_, _} ->
        {result, rng} =
          Search.run(combat, deck, rng, guide, Keyword.put(options, :root_frame, frame))

        {result.action, rng}
    end
  end

  def predict_frames(frames, schema, infer) do
    packed =
      Timing.measure(:encoding_ms, fn ->
        frames |> Enum.map(&prepare/1) |> Tensor.pack(schema)
      end)

    infer.(packed)
  end
end
