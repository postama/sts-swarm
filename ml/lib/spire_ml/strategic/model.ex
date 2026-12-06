defmodule SpireML.Strategic.Model do
  @moduledoc "Masked policy over run decisions and a value predicting progress and victory."
  import Nx.Defn
  alias SpireML.{Encoder, PolicyValue}

  @progress_weight 0.75
  @win_weight 0.25
  @max_log_ratio :math.log(10)

  def prepare(%{observation: observation, actions: actions, previews: previews}),
    do: Encoder.prepare_run_frame(observation, actions, previews)

  defdelegate schema(prepared), to: PolicyValue
  defdelegate inputs(prepared, schema), to: PolicyValue

  def build(schema, config),
    do: PolicyValue.build(schema, config, "run_value", "run_outputs")

  def prediction(predict, parameters, schema, frame) do
    [result] = PolicyValue.predict_prepared(predict, parameters, schema, [prepare(frame)], 1)
    result
  end

  @doc "Computes fixed PPO advantages and TD(λ) targets in chronological replay order."
  def gae_targets(examples, values, gamma \\ 1.0, lambda \\ 0.95) do
    {rows, _} =
      examples
      |> Enum.zip(values)
      |> Enum.reverse()
      |> Enum.reduce({[], {0.0, 0.0, 0.0, 0.0}}, fn
        {%{done: done, step_progress: reward_progress, step_win: reward_win} = row,
         [progress, win]},
        {rows, future} ->
          {next_progress, next_win, next_gae_progress, next_gae_win} =
            if done, do: {0.0, 0.0, 0.0, 0.0}, else: future

          gae_progress =
            reward_progress + gamma * next_progress - progress +
              gamma * lambda * next_gae_progress

          gae_win = reward_win + gamma * next_win - win + gamma * lambda * next_gae_win

          row =
            Map.merge(row, %{
              value: [clamp(progress + gae_progress), clamp(win + gae_win)],
              advantage: @progress_weight * gae_progress + @win_weight * gae_win
            })

          {[row | rows], {progress, win, gae_progress, gae_win}}
      end)

    rows
  end

  defp clamp(value), do: min(max(value, 0.0), 1.0)

  def batch(examples, schema) do
    inputs = inputs(Enum.map(examples, & &1.prepared), schema)
    actions = Nx.axis_size(inputs["legal_mask"], 1)

    labels =
      Enum.map(examples, fn %{selected: selected, behavior: probability, value: value} = row ->
        selection = List.replace_at(List.duplicate(0.0, actions), selected, 1.0)

        advantage =
          case Map.fetch(row, :advantage) do
            {:ok, gae} -> [gae, 1.0]
            :error -> [0.0, 0.0]
          end

        selection ++ [probability | value] ++ advantage
      end)

    {inputs, Nx.tensor(labels, type: :f32)}
  end

  @doc """
  PPO-Clip with batch-standardized advantages, squared value error, and a small entropy bonus.

  The importance ratio compares the current policy with the recorded behavior
  policy in replay. Progress supplies most of the utility, with extra credit
  for completing the campaign.
  """
  defn loss(labels, predictions) do
    actions = Nx.axis_size(predictions, 1) - 2
    selection = Nx.slice_along_axis(labels, 0, actions, axis: 1)
    behavior = Nx.slice_along_axis(labels, actions, 1, axis: 1) |> Nx.squeeze(axes: [1])
    targets = Nx.slice_along_axis(labels, actions + 1, 2, axis: 1)
    gae = Nx.slice_along_axis(labels, actions + 3, 1, axis: 1) |> Nx.squeeze(axes: [1])
    has_gae = Nx.slice_along_axis(labels, actions + 4, 1, axis: 1) |> Nx.squeeze(axes: [1])
    logits = Nx.slice_along_axis(predictions, 0, actions, axis: 1)
    values = Nx.slice_along_axis(predictions, actions, 2, axis: 1)

    log_policy = Axon.Activations.log_softmax(logits, axis: 1)
    chosen = Nx.sum(selection * log_policy, axes: [1])
    log_ratio = chosen - Nx.log(Nx.max(behavior, 1.0e-8))
    ratio = Nx.exp(Nx.min(log_ratio, @max_log_ratio))
    clipped = Nx.clip(ratio, 0.8, 1.2)
    difference = targets - values
    monte_carlo = Nx.sum(difference * Nx.tensor([@progress_weight, @win_weight]), axes: [1])
    raw = Nx.select(Nx.not_equal(has_gae, 0), gae, monte_carlo)
    centered = raw - Nx.mean(raw)
    scale = Nx.sqrt(Nx.mean(Nx.pow(centered, 2)) + 1.0e-8)
    advantage = stop_grad(centered / Nx.max(scale, 1.0e-4))
    surrogate = Nx.min(ratio * advantage, clipped * advantage)
    entropy = -Nx.sum(Nx.exp(log_policy) * log_policy, axes: [1])

    Nx.mean(-surrogate - 0.01 * entropy) + Nx.mean(Nx.pow(difference, 2))
  end
end
