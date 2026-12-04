defmodule SpireML.SwarmLearner do
  @moduledoc "Continues a Tactical checkpoint using a completed signed swarm manifest."

  alias SpireML.{Artifact, Export, SwarmStore, Trainer}
  alias SpireML.Tactical.Model
  alias SpireSwarm.{Experience, Protocol}
  alias SpireTactical.Features

  def run(options) do
    store = SwarmStore.open(Keyword.fetch!(options, :store))
    root = Keyword.get(options, :root, "artifacts")
    checkpoint_id = Keyword.fetch!(options, :checkpoint)
    compiler = Keyword.get(options, :compiler, "exla")
    manifest_id = Keyword.fetch!(options, :manifest_id)
    room = Keyword.fetch!(options, :room)
    admin = Keyword.fetch!(options, :admin)
    {manifest, results} = completed!(store, room, admin, manifest_id)
    checkpoint = Artifact.read(root, :tactical_checkpoint, checkpoint_id)
    verify_model!(store, manifest, checkpoint_id, checkpoint.schema)

    examples =
      Enum.flat_map(results, fn result ->
        store
        |> SwarmStore.read(result["digest"])
        |> Experience.verify!(result, manifest)
        |> Experience.examples(checkpoint.schema.vocabulary)
      end)

    if examples == [], do: raise(ArgumentError, "manifest has no terminal training decisions")

    experiment = Artifact.read(root, :tactical_experiment, checkpoint.experiment)
    config = experiment.spec["model"]
    epochs = Keyword.get(options, :epochs, config["epochs"])
    unless is_integer(epochs) and epochs > 0, do: raise(ArgumentError, "epochs must be positive")
    config = Map.put(config, "epochs", epochs)
    compiler_options = Trainer.compiler_options(compiler)
    round = checkpoint.round + 1
    start = Trainer.resume(checkpoint)

    {initial, state, losses} =
      Trainer.fit(
        Model,
        Model.build(checkpoint.schema, config),
        examples,
        checkpoint.schema,
        config,
        compiler_options,
        start,
        round
      )

    next =
      Artifact.write(root, :tactical_checkpoint, %{
        experiment: checkpoint.experiment,
        parent_checkpoint: checkpoint_id,
        swarm_manifest: manifest,
        experience_digests: Enum.map(results, & &1["digest"]),
        replay_decisions: length(examples),
        training_compiler: compiler,
        round: round,
        schema: checkpoint.schema,
        initial_parameters: Nx.serialize(initial.model_state),
        parameters: Nx.serialize(state.model_state),
        optimizer: Nx.serialize(state.optimizer_state),
        losses: losses
      })

    bundle =
      Export.run(next, Keyword.get(options, :out, Path.join(root, "models")),
        root: root,
        compiler: compiler
      )

    %{
      checkpoint_sha256: next,
      model_revision: SwarmStore.publish_model(store, bundle),
      manifest_id: manifest_id,
      chunks: length(results),
      training_decisions: length(examples)
    }
  end

  defp verify_model!(store, manifest, checkpoint_id, schema) do
    metadata = SwarmStore.model_schema(store, manifest["model_revision"])

    vocabulary =
      Map.new(schema.vocabulary, fn {category, index} ->
        {Features.category_key(category), index}
      end)

    unless metadata["checkpoint_sha256"] == checkpoint_id and
             metadata["version"] == schema.version and
             metadata["vocabulary"] == vocabulary,
           do:
             raise(
               ArgumentError,
               "manifest model was not exported from the supplied Tactical checkpoint"
             )
  end

  defp completed!(store, room, admin, id) do
    unless Regex.match?(~r/\A[A-Za-z0-9_-]{1,64}\z/, room) and
             Regex.match?(~r/\A[0-9a-f]{64}\z/, admin) and
             Regex.match?(~r/\A[A-Za-z0-9_.:-]{1,128}\z/, id) and id not in [".", ".."],
           do: raise(ArgumentError, "invalid room, authority key or manifest ID")

    authority = {room, Base.decode16!(admin, case: :lower)}
    index = SwarmStore.index(store, room, admin, id)
    manifest = read_message!(store, index["#{id}/manifest"])

    unless manifest["type"] == "manifest" and manifest["id"] == id and
             manifest["workload"] == "tactical_self_play",
           do: raise(ArgumentError, "index does not contain the requested Tactical manifest")

    replica =
      case Protocol.new(manifest, authority) do
        {:ok, replica} -> replica
        {:error, reason} -> raise ArgumentError, "invalid Tactical manifest: #{reason}"
      end

    replica =
      Enum.reduce(0..(manifest["chunk_count"] - 1), replica, fn ordinal, replica ->
        entry = index["#{id}/chunks/#{ordinal}"] || raise(ArgumentError, "manifest is incomplete")
        result = read_message!(store, entry)

        unless result["type"] == "result" and result["chunk_index"] == ordinal,
          do: raise(ArgumentError, "completion index points to a different chunk")

        case Protocol.accept_result(replica, result) do
          {:ok, :accepted, updated} -> updated
          {:error, reason} -> raise ArgumentError, "invalid Tactical result #{ordinal}: #{reason}"
        end
      end)

    {manifest, replica.results |> Enum.sort() |> Enum.map(&elem(&1, 1))}
  end

  defp read_message!(store, hash) do
    case store |> SwarmStore.read(hash) |> Protocol.decode() do
      {:ok, message} -> message
      {:error, reason} -> raise ArgumentError, "invalid indexed swarm message: #{reason}"
    end
  end
end
