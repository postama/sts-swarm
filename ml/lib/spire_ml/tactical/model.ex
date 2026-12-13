defmodule SpireML.Tactical.Model do
  @moduledoc "Masked policy over public legal references and a two-component combat value."
  import Nx.Defn
  alias SpireML.{Native, PolicyValue, Trainer}

  def schema, do: Native.schema(:tactical)
  def schema(_prepared), do: schema()

  defdelegate inputs(prepared, schema), to: PolicyValue
  defdelegate predict_prepared(predict, parameters, schema, prepared, capacity), to: PolicyValue

  def batch(examples, schema) do
    inputs = inputs(Enum.map(examples, & &1.prepared), schema)
    actions = Nx.axis_size(inputs["legal_mask"], 1)

    labels =
      Enum.map(examples, fn %{policy: policy, value: [win, hp]} ->
        policy ++ List.duplicate(0.0, actions - length(policy)) ++ [win, hp]
      end)

    {inputs, Nx.tensor(labels, type: :f32)}
  end

  def build(schema, config),
    do: PolicyValue.build(schema, config, "combat_value", "combat_outputs")

  @doc false
  def initialize(prepared, schema, config, compiler) do
    network = build(schema, config)
    {_, predict} = Axon.build(network, compiler)
    inputs = inputs([prepared], schema)
    labels = Nx.broadcast(0.0, {1, Nx.axis_size(inputs["legal_mask"], 1) + 2})
    state = Trainer.initialize(__MODULE__, network, {inputs, labels}, config, compiler)
    %{network: network, predict: predict, state: state, schema: schema, checkpoint: nil}
  end

  defn loss(labels, predictions) do
    actions = Nx.axis_size(labels, 1) - 2
    policy = Nx.slice_along_axis(labels, 0, actions, axis: 1)
    logits = Nx.slice_along_axis(predictions, 0, actions, axis: 1)
    target_values = Nx.slice_along_axis(labels, actions, 2, axis: 1)
    values = Nx.slice_along_axis(predictions, actions, 2, axis: 1)
    log_policy = Axon.Activations.log_softmax(logits, axis: 1)

    Nx.mean(-Nx.sum(policy * log_policy, axes: [1])) +
      4.0 * Nx.mean(Nx.pow(target_values - values, 2))
  end
end
