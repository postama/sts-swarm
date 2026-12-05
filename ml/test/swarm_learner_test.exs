defmodule SpireML.SwarmLearnerTest do
  use ExUnit.Case, async: true

  alias SpireML.{Artifact, Export, SwarmLearner, SwarmStore, Trainer}
  alias SpireML.Tactical.{Benchmark, Model, Position}
  alias SpireSwarm.{Experience, Protocol}

  @ort Path.expand("../../swarm/web/node_modules/onnxruntime-web", __DIR__)
  @parity_script Path.join(__DIR__, "onnx_parity.mjs")

  test "learns once per durable chunk, continues Adam, and exports the updated network" do
    root = Path.join(System.tmp_dir!(), "swarm-learn-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)
    compiler = if Code.ensure_loaded?(EXLA), do: "exla", else: "evaluator"

    %{checkpoint: checkpoint, prior: prior, manifest: manifest, options: options, result: result} =
      fixture(root, compiler)

    assert_raise ArgumentError, "manifest is incomplete", fn -> SwarmLearner.run(options) end

    store = SwarmStore.open(root)

    {:ok, replica} =
      Protocol.new(manifest, {"test", Base.decode16!(options[:admin], case: :lower)})

    assert {:ok, :accepted, replica} = Protocol.accept_result(replica, result)
    other = %{result | "peer_id" => "browser-b"}
    assert {:ok, :duplicate, replica} = Protocol.accept_result(replica, other)
    assert map_size(replica.results) == 1

    index!(root, options[:admin], manifest["id"], "chunks/0", other)
    blob_path = Path.join([root, "blobs", result["digest"]])
    bytes = File.read!(blob_path)
    File.write!(blob_path, bytes <> " ")
    assert_raise ArgumentError, "swarm blob SHA-256 mismatch", fn -> SwarmLearner.run(options) end
    File.write!(blob_path, bytes)

    outcome = SwarmLearner.run(options)
    assert outcome.chunks == 1
    assert outcome.training_decisions == 1
    assert outcome.checkpoint_sha256 != checkpoint
    assert outcome.model_revision != manifest["model_revision"]

    next = Artifact.read(root, :tactical_checkpoint, outcome.checkpoint_sha256)
    assert next.parent_checkpoint == checkpoint
    assert next.round == prior.round + 1
    assert next.schema == prior.schema
    assert next.experience_digests == [result["digest"]]
    assert next.training_compiler == compiler
    assert next.initial_parameters == prior.parameters
    assert next.parameters != prior.parameters
    assert next.optimizer != prior.optimizer
    assert adam_step(next.optimizer) == adam_step(prior.optimizer) + 1

    metadata = SwarmStore.model_schema(store, outcome.model_revision)
    assert metadata["checkpoint_sha256"] == outcome.checkpoint_sha256

    if System.find_executable("node") && (File.dir?(@ort) || System.get_env("SPIRE_ONNX_RUNTIME")) do
      bundle = Path.join([root, "models", outcome.model_revision])
      assert {output, 0} = System.cmd("node", [@parity_script, bundle], stderr_to_stdout: true)
      assert %{"policy" => policy, "value" => value} = JSON.decode!(output)
      assert max(policy, value) < 1.0e-4
    end
  end

  defp fixture(root, compiler) do
    store = SwarmStore.open(root)

    model = %{
      "width" => 8,
      "heads" => 2,
      "seed" => 41,
      "batch_size" => 2,
      "epochs" => 1,
      "learning_rate" => 0.003
    }

    [%{combat: combat} | _] = Benchmark.cases(:lethal, [1])
    prepared = Model.prepare(Position.frame(combat))
    schema = Model.schema([prepared])
    policy = [1.0 | List.duplicate(0.0, length(prepared.actions) - 1)]
    example = %{prepared: prepared, policy: policy, value: [1.0, 0.5]}
    network = Model.build(schema, model)

    {_, state, _} =
      Trainer.fit(
        Model,
        network,
        [example],
        schema,
        model,
        Trainer.compiler_options(compiler),
        nil,
        1
      )

    experiment =
      Artifact.write(root, :tactical_experiment, %{
        spec: %{"model" => model, "search" => %{"depth" => 4, "exploration" => 1.4}},
        provenance: %{}
      })

    prior = %{
      experiment: experiment,
      round: 1,
      schema: schema,
      parameters: Nx.serialize(state.model_state),
      optimizer: Nx.serialize(state.optimizer_state)
    }

    checkpoint = Artifact.write(root, :tactical_checkpoint, prior)
    bundle = Export.run(checkpoint, Path.join(root, "models"), root: root, compiler: compiler)
    revision = SwarmStore.publish_model(store, bundle)
    {public, private} = :crypto.generate_key(:eddsa, :ed25519)
    admin = Base.encode16(public, case: :lower)
    id = "test-round"

    body = %{
      "type" => "manifest",
      "protocol_version" => Protocol.version(),
      "id" => id,
      "engine_version" => "test",
      "workload" => "tactical_self_play",
      "model_revision" => revision,
      "simulations" => 4,
      "start_seed" => 5,
      "chunk_size" => 1,
      "chunk_count" => 1
    }

    {:ok, manifest} = Protocol.sign(body, "test", private)
    index!(root, admin, id, "manifest", manifest)

    terminal = %{hp: 5, hp_fraction: 0.5, won: true}
    episodes = [Experience.episode(5, terminal, [{prepared, policy, 0}])]
    assert [^example] = Experience.examples(episodes, schema.vocabulary)
    digest = SwarmStore.put(store, Experience.encode(manifest, 0, episodes))

    result = %{
      "type" => "result",
      "protocol_version" => Protocol.version(),
      "manifest_id" => id,
      "chunk_index" => 0,
      "peer_id" => "browser-a",
      "summary" => Experience.summary(episodes),
      "digest" => digest
    }

    options = [
      root: root,
      store: root,
      checkpoint: checkpoint,
      manifest_id: id,
      room: "test",
      admin: admin,
      compiler: compiler
    ]

    %{checkpoint: checkpoint, prior: prior, manifest: manifest, options: options, result: result}
  end

  defp index!(root, admin, manifest, path, message) do
    address = SwarmStore.put(SwarmStore.open(root), JSON.encode!(message))
    entry = Path.join([root, "rooms", "test", "v3", admin, manifest, path])
    File.mkdir_p!(Path.dirname(entry))
    File.write!(entry, address)
  end

  defp adam_step(bytes) do
    {_, %{count: count}} = Nx.deserialize(bytes)
    Nx.to_number(count)
  end
end
