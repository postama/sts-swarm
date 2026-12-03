defmodule SpireML.PolicyValue do
  @moduledoc false
  import Nx.Defn
  alias SpireML.{Encoder, Model}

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

  defp decode(logits_and_value, action_count) do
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

  defp action_capacity(count) when count <= 2, do: 2
  defp action_capacity(count) when count <= 4, do: 4
  defp action_capacity(count), do: div(count + 7, 8) * 8
end
