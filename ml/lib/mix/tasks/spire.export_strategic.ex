defmodule Mix.Tasks.Spire.ExportStrategic do
  @shortdoc "Regenerates the Strategic browser parity fixture with CPU EXLA"
  use Mix.Task

  alias Spire.{Codec, ModelObservation}
  alias SpireML.{Encoder, Export, PolicyValue, Scenario, Strategic, Trainer}
  alias SpireML.Export.Graph
  alias SpireML.Strategic.{Model, Runner}
  alias SpireML.Tactical.Inference
  alias SpireSwarm.Experience
  alias SpireTactical.Features

  @cards [
    "BGInflame+",
    "BGDemon Form+",
    "BGTwin Strike+",
    "BGTwin Strike+",
    "BGUppercut+",
    "BGUppercut+",
    "BGWhirlwind+",
    "BGImpervious+",
    "BGShrug It Off+",
    "BGShrug It Off+"
  ]
  @kinds [:neow, :path, :reward, :campfire, :shop, :event]

  @impl true
  def run([out | vocabulary_file]) when length(vocabulary_file) <= 1 do
    Mix.Task.run("app.start")
    File.mkdir_p!(out)

    models =
      "experiments/strategic.v4.json"
      |> File.read!()
      |> JSON.decode!()
      |> Map.fetch!("models")

    frames = frames(models["tactical"])
    prepared = Enum.map(frames, & &1.prepared)
    schema = Model.schema(prepared)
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

    adam = Polaris.Optimizers.adam(learning_rate: 0.003, eps_root: 0.0)
    {init_step, update} = Axon.Loop.train_step(network, &Model.loss/2, adam)
    batch = {inputs, labels}
    state = Nx.Defn.jit(init_step, options).(batch, parameters)
    updated = Nx.Defn.jit(update, options).(batch, state).model_state
    after_step = PolicyValue.predict_prepared(predict, updated, schema, prepared, length(frames))
    weights = Graph.parameters(parameters, "run_value")
    adam_on_gradient = Export.adam_on_gradient(adam, parameters, gradient, options)

    fixture = %{
      reference_compiler: "exla",
      version: Features.version(),
      width: width,
      heads: heads,
      layers: layers,
      vocab_size: map_size(schema.vocabulary) + 2,
      vocabulary: Map.new(schema.vocabulary, fn {key, i} -> {Features.category_key(key), i} end),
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
          |> Map.put(:compact, Experience.encode_frame(frame.prepared))
          |> Map.put(
            :before,
            hd(PolicyValue.predict_prepared(predict, parameters, schema, [frame.prepared], 1))
          )
          |> Map.put(:input_sha256, input_digests(Model.inputs([frame.prepared], schema)))
        end),
      gae: gae_fixture()
    }

    File.write!(Path.join(out, "model.onnx"), Graph.encode(weights, width, heads, layers))
    File.write!(Path.join(out, "parity.json.gz"), :zlib.gzip(JSON.encode!(fixture)))

    for path <- vocabulary_file do
      rows =
        fixture.vocabulary
        |> Enum.sort_by(&elem(&1, 1))
        |> Enum.map(&elem(&1, 0))
        |> Enum.chunk_every(4)
        |> Enum.map_join(fn keys ->
          "  " <> Enum.map_join(keys, ", ", &JSON.encode!/1) <> ",\n"
        end)

      File.write!(path, """
      // Index order from the Strategic EXLA parity fixture. 0 is padding and 1 is unknown.
      const categories = [
      #{rows}];

      export const strategicVocabulary = Object.fromEntries(categories.map((key, i) => [key, i + 2]));
      """)
    end
  end

  defp frames(config) do
    recipe = %{"mode" => "run", "cards" => @cards, "copies" => 1}
    {run, rng} = Scenario.build(recipe, 102)
    run = update_in(run.items.state.actors["player"], &%{&1 | hp: 999, max_hp: 999})
    key = make_ref()

    visit = fn state, frame ->
      kind = kind(frame)
      captured = Process.get(key, %{})

      if kind && not Map.has_key?(captured, kind) do
        Process.put(
          key,
          Map.put(captured, kind, %{
            kind: kind,
            act: frame.observation.region,
            run: Codec.encode_run(state),
            actions:
              Enum.map(frame.actions, fn action ->
                inspect(ModelObservation.engine_action(state, action))
              end),
            prepared: Encoder.prepare_run_frame(frame.observation, frame.actions, frame.previews)
          })
        )
      end
    end

    search = [
      simulations: 4,
      depth: 6,
      potion_pool: Spire.Content.BoardGame.Potions.shuffled_deck(0)
    ]

    tactical = Strategic.initialize_tactical(recipe, 102, config)

    Inference.with_guide(
      {tactical.predict, tactical.state.model_state, tactical.schema},
      1,
      fn guide ->
        Runner.play(run, rng, :heuristic, guide, search, 2_000, visit: visit)
      end
    )

    captured = Process.delete(key)
    Enum.map(@kinds, &Map.fetch!(captured, &1))
  end

  defp kind(%{observation: %{phase: :opening_start}}), do: :neow

  defp kind(%{observation: %{region: :beyond, phase: :travel}, actions: [{:enter_room, _} | _]}),
    do: :path

  defp kind(%{observation: %{phase: :room, room: :campfire}}), do: :campfire

  defp kind(%{observation: %{region: :city, room: :shop, shop: shop}}) when not is_nil(shop),
    do: :shop

  defp kind(%{observation: %{phase: :event}, actions: [{:event, _} | _]}), do: :event

  defp kind(%{actions: actions}) do
    if Enum.any?(actions, &match?({:claim_reward, :normal, {:claim_run_reward, _}}, &1)),
      do: :reward
  end

  defp examples(prepared, before) do
    prepared
    |> Enum.zip(before)
    |> Enum.with_index(fn {frame, %{policy: policy}}, i ->
      selected = rem(i, length(frame.actions))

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
