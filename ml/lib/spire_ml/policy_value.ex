defmodule SpireML.PolicyValue do
  @moduledoc false
  import Nx.Defn
  alias SpireML.{Encoder, Model}

  def schema(prepared), do: prepared |> Stream.flat_map(& &1) |> Encoder.schema_from_prepared()

  def inputs(prepared, schema),
    do: prepared |> SpireTactical.Features.policy_arrays(schema) |> Encoder.tensors()

  def build(schema, config, value_name, outputs_name) do
    features = Model.features(:attention, schema, config)
    mask = Axon.input("legal_mask", shape: {nil, nil})
    logits = Axon.dense(features, 1, name: "policy_logits")
    values = Axon.dense(features, 2, name: value_name)
    Axon.layer(&heads/4, [logits, values, mask], name: outputs_name)
  end

  def predict_prepared(predict, parameters, schema, prepared, capacity) do
    padded = prepared ++ List.duplicate([], capacity - length(prepared))
    rows = predict.(parameters, inputs(padded, schema)) |> Nx.to_list()

    Enum.zip_with(prepared, rows, fn actions, row ->
      decode(row, length(actions))
    end)
  end

  def decode(logits_and_value, action_count) do
    {logits, value} = Enum.split(logits_and_value, -2)
    logits = Enum.take(logits, action_count)
    max_logit = Enum.max(logits)
    weights = Enum.map(logits, &:math.exp(&1 - max_logit))
    sum = Enum.sum(weights)
    %{policy: Enum.map(weights, &(&1 / sum)), value: value}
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
end
