defmodule SpireML.TacticalModelTest do
  use ExUnit.Case, async: true
  alias Spire.{RNG, State}
  alias SpireML.Encoder
  alias SpireML.Tactical.{Benchmark, Model, Position}

  test "scores exactly the legal actions, masks padding, and learns from a terminal target" do
    [test_case | _] = Benchmark.cases(:lethal, 1..1)
    frame = Position.frame(test_case.combat)
    prepared = Model.prepare(frame)
    schema = Model.schema([prepared])
    single_inputs = Model.inputs([prepared], schema)
    doubled_inputs = Model.inputs([prepared, prepared], schema)
    assert single_inputs["tokens"] == doubled_inputs["tokens"]
    assert single_inputs["token_numbers"] == doubled_inputs["token_numbers"]
    target = [1.0 | List.duplicate(0.0, length(prepared) - 1)]
    batch = Model.batch([%{prepared: prepared, policy: target, value: [1.0, 0.5]}], schema)
    {inputs, labels} = batch
    network = Model.build(schema, %{"width" => 8, "heads" => 2})

    {init, update} =
      Axon.Loop.train_step(network, &Model.loss/2, Polaris.Optimizers.adam(), seed: 7)

    state = Nx.Defn.jit(init).(batch, Axon.ModelState.empty())
    updated = Nx.Defn.jit(update).(batch, state)
    {_, predict} = Axon.build(network)
    [out] = state.model_state |> predict.(inputs) |> Nx.to_list()
    assert Enum.at(out, length(frame.actions)) == -1.0e9

    assert Nx.to_number(Model.loss(labels, predict.(updated.model_state, inputs))) <
             Nx.to_number(Model.loss(labels, predict.(state.model_state, inputs)))

    %{policy: policy, value: [win, hp]} =
      Model.prediction(predict, updated.model_state, schema, frame)

    assert length(policy) == length(frame.actions)
    assert_in_delta Enum.sum(policy), 1.0, 1.0e-6
    assert win > 0 and win < 1
    assert hp > 0 and hp < 1

    other = hd(Benchmark.cases(:tradeoff, 1..1))
    other_frame = Position.frame(other.combat)
    batched = Model.predictions(predict, updated.model_state, schema, [frame, other_frame], 4)

    for {item, %{policy: batch_policy, value: batch_value}} <-
          Enum.zip([frame, other_frame], batched) do
      single = Model.prediction(predict, updated.model_state, schema, item)

      for {expected, actual} <-
            Enum.zip(single.policy ++ single.value, batch_policy ++ batch_value) do
        assert_in_delta expected, actual, 1.0e-6
      end
    end
  end

  test "changing the private RNG and hidden order leaves preview inputs unchanged" do
    [test_case | _] = Benchmark.cases(:lethal, 6..6)
    combat = test_case.combat
    zones = State.zones!(combat.state, combat.player)

    changed =
      State.put_zones(%{combat.state | rng: RNG.new(7)}, combat.player, %{
        zones
        | draw: Enum.reverse(zones.draw)
      })

    assert Model.prepare(Position.frame(combat)) ==
             Model.prepare(Position.frame(%{combat | state: changed}))
  end

  test "shared frame encoding preserves independent action features across enemy targets" do
    test_case =
      :act_one
      |> Benchmark.cases(1..1, :expanded)
      |> Enum.find(&(&1.variant == "BoardGame:3 Sentries"))

    frame = Position.frame(test_case.combat)
    assert length(frame.actions) > 3

    assert Model.prepare(frame) ==
             Enum.zip_with(frame.actions, frame.previews, fn action, preview ->
               Encoder.prepare_tactical(frame.observation, action, preview)
             end)
  end
end
