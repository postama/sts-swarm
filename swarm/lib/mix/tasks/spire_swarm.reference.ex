defmodule Mix.Tasks.SpireSwarm.Reference do
  use Mix.Task

  alias SpireSwarm.{EngineVersion, Protocol, Rollout}

  @shortdoc "Exports native results for the 32-chunk browser swarm manifest"

  @impl Mix.Task
  def run([path]) do
    Mix.Task.run("app.start")

    manifest = %{
      "type" => "manifest",
      "protocol_version" => 2,
      "id" => "combat-101-64-32-#{EngineVersion.version()}",
      "workload" => "combat",
      "start_seed" => 101,
      "chunk_size" => 64,
      "chunk_count" => 32,
      "engine_version" => EngineVersion.version()
    }

    :ok = Protocol.validate(manifest)

    results =
      0..(manifest["chunk_count"] - 1)
      |> Task.async_stream(
        fn index ->
          Rollout.run_chunk(
            :combat,
            manifest["start_seed"] + index * manifest["chunk_size"],
            manifest["chunk_size"]
          )
        end,
        max_concurrency: 4,
        timeout: :infinity
      )
      |> Enum.map(fn {:ok, result} -> result end)

    File.write!(path, JSON.encode!(%{manifest: manifest, results: results}))
  end

  def run(_args), do: Mix.raise("Usage: mix spire_swarm.reference PATH")
end
