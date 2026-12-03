defmodule SpireML.Tactical.Model do
  @moduledoc "Masked policy over public legal references and a two-component combat value."
  import Nx.Defn
  alias SpireML.{Encoder, Model}

  def prepare(%{observation: observation, actions: actions, previews: previews}) do
    Enum.zip_with(actions, previews, &Encoder.prepare_tactical(observation, &1, &2))
  end

  def schema(prepared), do: prepared |> Stream.flat_map(& &1) |> Encoder.schema_from_prepared()

  def inputs(prepared, schema) do
    actions = prepared |> Enum.map(&length/1) |> Enum.max() |> action_capacity()

    rows =
      Enum.flat_map(prepared, fn frame ->
        frame ++ List.duplicate(%{entities: [], action: [0.0, 0.0, 0.0]}, actions - length(frame))
      end)

    mask =
      Enum.map(prepared, fn frame ->
        List.duplicate(1.0, length(frame)) ++ List.duplicate(0.0, actions - length(frame))
      end)

    rows |> Encoder.batch(schema) |> Map.put("legal_mask", Nx.tensor(mask, type: :f32))
  end

  def batch(examples, schema) do
    inputs = inputs(Enum.map(examples, & &1.prepared), schema)
    actions = Nx.axis_size(inputs["legal_mask"], 1)

    labels =
      Enum.map(examples, fn %{policy: policy, value: [win, hp]} ->
        policy ++ List.duplicate(0.0, actions - length(policy)) ++ [win, hp]
      end)

    {inputs, Nx.tensor(labels, type: :f32)}
  end

  def build(schema, config) do
    features = Model.features(:attention, schema, config)
    mask = Axon.input("legal_mask", shape: {nil, nil})
    logits = Axon.dense(features, 1, name: "policy_logits")
    values = Axon.dense(features, 2, name: "combat_value")
    Axon.layer(&heads/4, [logits, values, mask], name: "combat_outputs")
  end

  def prediction(predict, parameters, schema, frame) do
    [result] = predictions(predict, parameters, schema, [frame], 1)
    result
  end

  def predictions(predict, parameters, schema, frames, capacity) do
    predict_prepared(predict, parameters, schema, Enum.map(frames, &prepare/1), capacity)
  end

  def predict_prepared(predict, parameters, schema, prepared, capacity) do
    padded = prepared ++ List.duplicate([], capacity - length(prepared))
    rows = predict.(parameters, inputs(padded, schema)) |> Nx.to_list()

    Enum.zip_with(prepared, rows, fn actions, row ->
      decode(row, length(actions))
    end)
  end

  defp decode(logits_and_value, action_count) do
    {logits, [win, hp]} = Enum.split(logits_and_value, -2)
    logits = Enum.take(logits, action_count)
    max_logit = Enum.max(logits)
    weights = Enum.map(logits, &:math.exp(&1 - max_logit))
    sum = Enum.sum(weights)
    %{policy: Enum.map(weights, &(&1 / sum)), value: [win, hp]}
  end

  defnp heads(logits, values, mask, _opts) do
    {batch, actions} = Nx.shape(mask)
    logits = Nx.select(Nx.not_equal(mask, 0), Nx.reshape(logits, {batch, actions}), -1.0e9)
    mask = Nx.new_axis(mask, 2)

    values =
      Nx.sum(Nx.reshape(values, {batch, actions, 2}) * mask, axes: [1]) /
        Nx.max(1, Nx.sum(mask, axes: [1]))

    Nx.concatenate([logits, Nx.sigmoid(values)], axis: 1)
  end

  defn loss(labels, predictions) do
    actions = Nx.axis_size(labels, 1) - 2
    policy = Nx.slice_along_axis(labels, 0, actions, axis: 1)
    logits = Nx.slice_along_axis(predictions, 0, actions, axis: 1)
    target_values = Nx.slice_along_axis(labels, actions, 2, axis: 1)
    values = Nx.slice_along_axis(predictions, actions, 2, axis: 1)
    log_policy = Axon.Activations.log_softmax(logits, axis: 1)
    Nx.mean(-Nx.sum(policy * log_policy, axes: [1])) + Nx.mean(Nx.pow(target_values - values, 2))
  end

  defp action_capacity(count) when count <= 2, do: 2
  defp action_capacity(count) when count <= 4, do: 4
  defp action_capacity(count), do: div(count + 7, 8) * 8
end
