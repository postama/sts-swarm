defmodule SpireML.TacticalModelTest do
  use ExUnit.Case, async: true

  alias SpireML.{Native, Trainer}
  alias SpireML.Tactical.Model

  test "native Adam clips the global gradient before accumulating moments" do
    {init, update} = Trainer.adam(0.003)
    params = %{first: Nx.tensor([0.0]), second: Nx.tensor([0.0])}
    gradient = %{first: Nx.tensor([60.0]), second: Nx.tensor([80.0])}
    step = Nx.Defn.jit(fn gradient, params -> update.(gradient, init.(params), params) end)

    {_, {_, %{mu: mu, nu: nu}}} = step.(gradient, params)
    assert_in_delta Nx.to_number(mu.first[0]), 0.3, 1.0e-6
    assert_in_delta Nx.to_number(mu.second[0]), 0.4, 1.0e-6
    assert_in_delta Nx.to_number(nu.first[0]), 0.009, 1.0e-6
    assert_in_delta Nx.to_number(nu.second[0]), 0.016, 1.0e-6
  end

  test "scores exactly the legal actions, masks padding, and learns from a terminal target" do
    [first_export, second_export | _] = Native.tactical_export_frames_nif()
    prepared = %{action_count: first_export.action_count, data: first_export.frame}
    other = %{action_count: second_export.action_count, data: second_export.frame}
    assert prepared.action_count > 1
    schema = Model.schema()
    single_inputs = Model.inputs([prepared], schema)
    doubled_inputs = Model.inputs([prepared, prepared], schema)
    assert single_inputs["tokens"] == doubled_inputs["tokens"]
    assert single_inputs["token_numbers"] == doubled_inputs["token_numbers"]

    target = [1.0 | List.duplicate(0.0, prepared.action_count - 1)]
    batch = Model.batch([%{prepared: prepared, policy: target, value: [1.0, 0.5]}], schema)
    {inputs, labels} = batch

    network =
      Model.build(schema, %{
        "width" => 8,
        "heads" => 2,
        "layers" => 2
      })

    {init, update} =
      Axon.Loop.train_step(network, &Model.loss/2, Polaris.Optimizers.adam(), seed: 7)

    state = Nx.Defn.jit(init).(batch, Axon.ModelState.empty())
    {_, predict} = Axon.build(network)
    [fresh] = Model.predict_prepared(predict, state.model_state, schema, [prepared], 1)

    assert fresh.policy ==
             List.duplicate(1.0 / prepared.action_count, prepared.action_count)

    step = Nx.Defn.jit(update)
    first = step.(batch, state)

    assert first.model_state.data["policy_logits"]["kernel"] !=
             state.model_state.data["policy_logits"]["kernel"]

    updated = Enum.reduce(1..4, state, fn _, current -> step.(batch, current) end)
    layers = ~w(board_1_attention_norm board_2_ffn_norm actor_effects combat_value policy_logits)

    for layer <- layers do
      assert state.model_state.data[layer] != updated.model_state.data[layer]
    end

    [out] = state.model_state |> predict.(inputs) |> Nx.to_list()
    changed_incidence = Map.update!(inputs, "action_joins", &Nx.multiply(&1, 0))
    [changed] = predict.(state.model_state, changed_incidence) |> Nx.to_list()
    assert Enum.take(out, -2) == Enum.take(changed, -2)

    assert Nx.to_number(Model.loss(labels, predict.(updated.model_state, inputs))) <
             Nx.to_number(Model.loss(labels, predict.(state.model_state, inputs)))

    [%{policy: policy, value: [win, hp]}] =
      Model.predict_prepared(predict, updated.model_state, schema, [prepared], 1)

    assert length(policy) == prepared.action_count
    assert_in_delta Enum.sum(policy), 1.0, 1.0e-6
    assert win > 0 and win < 1
    assert hp > 0 and hp < 1

    batched = Model.predict_prepared(predict, updated.model_state, schema, [prepared, other], 4)

    for {item, %{policy: batch_policy, value: batch_value}} <-
          Enum.zip([prepared, other], batched) do
      [single] = Model.predict_prepared(predict, updated.model_state, schema, [item], 1)

      for {expected, actual} <-
            Enum.zip(single.policy ++ single.value, batch_policy ++ batch_value) do
        assert_in_delta expected, actual, 1.0e-6
      end
    end
  end
end
