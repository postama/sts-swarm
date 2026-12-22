defmodule Mix.Tasks.SpireSwarm.EngineVersion do
  use Mix.Task

  @shortdoc "Writes the compiled swarm engine version as JSON"

  @impl Mix.Task
  def run([path]) do
    Mix.Task.run("compile")

    wasm_sha256 =
      SpireSwarm.EngineVersion.rust_wasm_sha256() ||
        Mix.raise("Missing swarm/web/rust_wasm/spire_wasm_bg.wasm; build spire_wasm first.")

    File.write!(
      path,
      JSON.encode!(%{
        engine_version: SpireSwarm.EngineVersion.version(),
        rust_wasm_sha256: wasm_sha256,
        schema_sha256: SpireSwarm.EngineVersion.schema_sha256(),
        trainer_sha256: SpireSwarm.EngineVersion.trainer_sha256()
      })
    )
  end

  def run(_args), do: Mix.raise("Usage: mix spire_swarm.engine_version PATH")
end
