defmodule SpireML.PolicyValue do
  @moduledoc false
  import Nx.Defn
  alias SpireML.{Encoder, Model}

  def inputs(prepared, schema),
    do: Encoder.batch(prepared, schema)

  def build(schema, config, value_name, outputs_name) do
    {board, actions, mask} = Model.features(schema, config)

    logits =
      Axon.dense(actions, 1,
        name: "policy_logits",
        kernel_initializer: :zeros,
        bias_initializer: :zeros
      )

    values =
      board
      |> Axon.dense(config["width"], activation: :tanh, name: value_name <> "_hidden")
      |> Axon.dense(2, activation: :sigmoid, name: value_name)

    Axon.layer(&heads/4, [logits, values, mask], name: outputs_name)
  end

  def predict_prepared(predict, parameters, schema, prepared, capacity) do
    pad_count = max(0, capacity - length(prepared))

    padded =
      if pad_count > 0, do: prepared ++ List.duplicate(hd(prepared), pad_count), else: prepared

    rows = predict.(parameters, inputs(padded, schema)) |> Nx.to_list()

    Enum.zip_with(prepared, rows, fn frame, row ->
      decode(row, Encoder.action_count(frame))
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
    Nx.concatenate([logits, values], axis: 1)
  end
end
