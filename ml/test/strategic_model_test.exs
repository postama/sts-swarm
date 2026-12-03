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

  test "constant advantages leave a finite loss with no policy gradient at uniform logits" do
    labels = Nx.tensor([[1, 0, 0.5, 0.25, 0.0], [0, 1, 0.5, 0.25, 0.0]])
    predictions = Nx.tensor([[0.0, 0.0, 0.5, 0.5], [0.0, 0.0, 0.5, 0.5]])

    assert_in_delta Nx.to_number(Model.loss(labels, predictions)),
                    (0.25 ** 2 + 0.5 ** 2) / 2 - 0.01 * :math.log(2),
                    1.0e-6

    assert [[0.0, 0.0, 0.125, 0.25], [0.0, 0.0, 0.125, 0.25]] ==
             Nx.to_list(gradient(labels, predictions))
  end

  test "relative advantage favors the higher return even when both returns miss the baseline" do
    labels = Nx.tensor([[1, 0, 0, 0.5, 0.2, 0.0], [0, 1, 0, 0.5, 0.3, 0.0]])
    predictions = Nx.tensor([[0.0, 0.0, -1.0e9, 0.5, 0.5], [0.0, 0.0, -1.0e9, 0.5, 0.5]])

    assert [
             [lower_selected, lower_other, lower_masked, lower_progress, lower_win],
             [higher_other, higher_selected, higher_masked, higher_progress, higher_win]
           ] =
             Nx.to_list(gradient(labels, predictions))

    assert lower_selected > 0 and lower_other < 0
    assert higher_selected < 0 and higher_other > 0
    assert lower_masked == 0.0 and higher_masked == 0.0
    assert_in_delta lower_progress, 0.15, 1.0e-6
    assert_in_delta higher_progress, 0.10, 1.0e-6
    assert lower_win == 0.25 and higher_win == 0.25
  end

  test "clipping stops policy gradients past both trust region boundaries" do
    # Uniform logits give a chosen probability of 0.5 and zero entropy gradient.
    # The higher-return row has ratio 2.0 and the lower-return row has ratio 0.5.
    labels = Nx.tensor([[1, 0, 0.25, 0.30, 0.0], [0, 1, 1.0, 0.20, 0.0]])
    predictions = Nx.tensor([[0.0, 0.0, 0.5, 0.5], [0.0, 0.0, 0.5, 0.5]])

    [
      [high_selected, high_other, higher_progress, higher_win],
      [low_other, low_selected, lower_progress, lower_win]
    ] =
      Nx.to_list(gradient(labels, predictions))

    assert [high_selected, high_other, low_selected, low_other] == [0.0, 0.0, 0.0, 0.0]
    assert_in_delta higher_progress, 0.10, 1.0e-6
    assert_in_delta lower_progress, 0.15, 1.0e-6
    assert higher_win == 0.25 and lower_win == 0.25
  end

  defn(gradient(labels, predictions), do: grad(predictions, &Model.loss(labels, &1)))
end
