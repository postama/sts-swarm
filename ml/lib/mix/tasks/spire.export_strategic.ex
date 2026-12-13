defmodule Mix.Tasks.Spire.ExportStrategic do
  @shortdoc "Regenerates the Strategic browser parity fixture with CPU EXLA"
  use Mix.Task

  alias SpireML.{Export, Native, PolicyValue, Strategic, Trainer}
  alias SpireML.Export.Graph
  alias SpireML.Strategic.Model

  @impl true
  def run([out]) do
    Mix.Task.run("app.start")
    File.mkdir_p!(out)

    models =
      "experiments/strategic.v4.json"
      |> File.read!()
      |> JSON.decode!()
      |> Map.fetch!("models")

    frames = frames(models["tactical"])
    prepared = Enum.map(frames, & &1.prepared)
    schema = Model.schema()
    options = Trainer.compiler_options("exla")
    config = models["strategic"]

    %{"width" => width, "heads" => heads, "layers" => layers} = config
    network = Model.build(schema, config)
    {init, predict} = Axon.build(network, [seed: 41] ++ options)
    inputs = Model.inputs(prepared, schema)
    parameters = init.(inputs, Axon.ModelState.empty())
    before = PolicyValue.predict_prepared(predict, parameters, schema, prepared, length(frames))
    {_, labels} = Model.batch(examples(prepared, before), schema)
    loss = Nx.Defn.jit(&Model.loss/2, options)

    gradient =
      Nx.Defn.jit(
        fn params -> Nx.Defn.grad(params, &Model.loss(labels, predict.(&1, inputs))) end,
        options
      ).(parameters)

    adam = Trainer.adam(0.003, eps_root: 0.0)
    {init_step, update} = Axon.Loop.train_step(network, &Model.loss/2, adam)
    batch = {inputs, labels}
    state = Nx.Defn.jit(init_step, options).(batch, parameters)
    updated = Nx.Defn.jit(update, options).(batch, state).model_state
    after_step = PolicyValue.predict_prepared(predict, updated, schema, prepared, length(frames))
    weights = Graph.parameters(parameters, "run_value")
    adam_on_gradient = Export.adam_on_gradient(adam, parameters, gradient, options)

    fixture = %{
      reference_compiler: "exla",
      version: Native.feature_version(),
      width: width,
      heads: heads,
      layers: layers,
      vocab_size: schema.vocabulary_capacity,
      vocabulary: schema.vocabulary,
      weights: Enum.map(weights, fn {name, _, shape, _} -> %{name: name, shape: shape} end),
      weight_data: encode_weights(weights),
      gradient: encode_weights(Graph.parameters(gradient, "run_value")),
      post_weights: encode_weights(Graph.parameters(adam_on_gradient, "run_value")),
      inputs: pack(inputs),
      labels: Nx.to_list(labels),
      before: before,
      after: after_step,
      pre_loss: Nx.to_number(loss.(labels, predict.(parameters, inputs))),
      post_loss: Nx.to_number(loss.(labels, predict.(updated, inputs))),
      frames:
        Enum.map(frames, fn frame ->
          frame
          |> Map.delete(:prepared)
          |> Map.put(
            :before,
            hd(PolicyValue.predict_prepared(predict, parameters, schema, [frame.prepared], 1))
          )
          |> Map.put(:input_sha256, input_digests(Model.inputs([frame.prepared], schema)))
        end),
      gae: gae_fixture()
    }

    File.write!(Path.join(out, "parity.json.gz"), :zlib.gzip(JSON.encode!(fixture)))
  end

  defp frames(config) do
    tactical = Strategic.initialize_tactical(102, config)

    {cfg_json, weights} =
      Native.serialize_model(tactical.state.model_state, config, "combat_value")

    Native.strategic_export_frames_nif(cfg_json, weights)
    |> Enum.map(fn f ->
      %{
        kind: String.to_existing_atom(f.kind),
        act: String.to_existing_atom(f.act),
        run: f.run_json,
        actions: f.actions_debug,
        compact: JSON.decode!(f.compact_json),
        prepared: %{action_count: f.action_count, data: f.frame}
      }
    end)
  end

  defp examples(prepared, before) do
    prepared
    |> Enum.zip(before)
    |> Enum.with_index(fn {frame, %{policy: policy}}, i ->
      selected = rem(i, frame.action_count)

      %{
        prepared: frame,
        selected: selected,
        behavior: min(1.0, Enum.at(policy, selected) * Enum.at([1.6, 0.6, 1, 1, 1, 1], i)),
        advantage: Enum.at([-1, 1, -0.6, 0.1, 0.3, -0.4], i),
        value: [i / 7, rem(i, 2)]
      }
    end)
  end

  defp pack(inputs) do
    Map.new(inputs, fn {name, tensor} ->
      {name, Nx.to_list(tensor)}
    end)
  end

  defp input_digests(inputs) do
    Map.new(inputs, fn {name, tensor} ->
      {name,
       Nx.to_binary(tensor) |> then(&:crypto.hash(:sha256, &1)) |> Base.encode16(case: :lower)}
    end)
  end

  defp encode_weights(tensors), do: tensors |> Enum.map_join(&elem(&1, 3)) |> Base.encode64()

  defp gae_fixture do
    rows =
      Enum.map([{0.125, 0.0, false}, {0.25, 0.0, true}, {0.0, 1.0, true}], fn {p, w, done} ->
        %{step_progress: p, step_win: w, done: done}
      end)

    values = [[0.25, 0.5], [0.5, 0.25], [0.5, 0.5]]
    %{rows: rows, values: values, targets: Model.gae_targets(rows, values)}
  end
end
