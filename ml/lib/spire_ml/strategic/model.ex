defmodule SpireML.Strategic.Model do
  @moduledoc "Masked policy over run decisions and a value predicting progress and victory."
  import Nx.Defn
  alias SpireML.{Encoder, PolicyValue}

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

  def batch(examples, schema) do
    inputs = inputs(Enum.map(examples, & &1.prepared), schema)
    actions = Nx.axis_size(inputs["legal_mask"], 1)

    labels =
      Enum.map(examples, fn %{selected: selected, behavior: probability, value: value} ->
        selection = List.replace_at(List.duplicate(0.0, actions), selected, 1.0)
        selection ++ [probability | value]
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
    actions = Nx.axis_size(labels, 1) - 3
    selection = Nx.slice_along_axis(labels, 0, actions, axis: 1)
    behavior = Nx.slice_along_axis(labels, actions, 1, axis: 1) |> Nx.squeeze(axes: [1])
    targets = Nx.slice_along_axis(labels, actions + 1, 2, axis: 1)
    logits = Nx.slice_along_axis(predictions, 0, actions, axis: 1)
    values = Nx.slice_along_axis(predictions, actions, 2, axis: 1)

    log_policy = Axon.Activations.log_softmax(logits, axis: 1)
    chosen = Nx.sum(selection * log_policy, axes: [1])
    ratio = Nx.exp(chosen - Nx.log(Nx.max(behavior, 1.0e-8)))
    clipped = Nx.clip(ratio, 0.8, 1.2)
    difference = targets - values
    raw = Nx.sum(difference * Nx.tensor([0.75, 0.25]), axes: [1])
    centered = raw - Nx.mean(raw)
    scale = Nx.sqrt(Nx.mean(Nx.pow(centered, 2)) + 1.0e-8)
    advantage = stop_grad(centered / Nx.max(scale, 1.0e-4))
    surrogate = Nx.min(ratio * advantage, clipped * advantage)
    entropy = -Nx.sum(Nx.exp(log_policy) * log_policy, axes: [1])

    Nx.mean(-surrogate - 0.01 * entropy) + Nx.mean(Nx.pow(difference, 2))
  end
end
