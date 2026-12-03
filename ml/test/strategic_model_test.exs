defmodule SpireML.StrategicModelTest do
  use ExUnit.Case, async: true

  import Nx.Defn
  alias SpireML.Strategic.Model

  test "forces padding out of policy and bounds both value components" do
    context = %{
      fields: List.duplicate(0.0, elem(SpireML.Encoder.input_shapes()["entity_fields"], 2)),
      tokens: [],
      joins: [0.0, 0.0]
    }

    frame = [%{entities: [context], action: [0.0, 0.0, 0.0]}]
    schema = Model.schema([frame])

    {inputs, labels} =
      Model.batch([%{prepared: frame, selected: 0, behavior: 1.0, value: [0.25, 0.0]}], schema)

    assert Nx.to_list(inputs["legal_mask"]) == [[1.0, 0.0]]
    assert Nx.to_list(labels) == [[1.0, 0.0, 1.0, 0.25, 0.0]]
    network = Model.build(schema, %{"width" => 8, "heads" => 2})
    {init, predict} = Axon.build(network, seed: 41)

    assert [[_legal, -1.0e9, progress, win]] =
             inputs |> init.(Axon.ModelState.empty()) |> predict.(inputs) |> Nx.to_list()

    assert progress > 0 and progress < 1
    assert win > 0 and win < 1
  end

  test "advantage increases the selected logit only when the return beats the baseline" do
    predictions = Nx.tensor([[0.0, 0.0, -1.0e9, 0.5, 0.5]])

    for {target, sign} <- [{1.0, -1}, {0.0, 1}] do
      labels = Nx.tensor([[1, 0, 0, 0.5, target, target]])

      assert [[selected, other, masked, progress, win]] =
               Nx.to_list(gradient(labels, predictions))

      assert masked == 0.0
      assert selected * sign > 0
      assert other * sign < 0
      assert progress * sign > 0
      assert win * sign > 0
    end
  end

  defn(gradient(labels, predictions), do: grad(predictions, &Model.loss(labels, &1)))
end
