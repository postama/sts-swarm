defmodule SpireML.Manifest do
  @moduledoc "Records the Rust simulator and source provenance of local experiments."
  alias SpireML.Artifact

  def provenance do
    {revision, 0} = System.cmd("git", ["rev-parse", "HEAD"])
    sim = Path.expand("../../../sim", __DIR__)

    source_files =
      (Path.wildcard(Path.join(sim, "crates/{spire_core,spire_nif}/src/**/*.rs")) ++
         [
           Path.join(sim, "Cargo.toml"),
           Path.join(sim, "Cargo.lock"),
           Path.join(sim, "data/board_game_catalog.json")
         ])
      |> Enum.sort()

    source_digest =
      source_files
      |> Enum.map(fn file -> {Path.relative_to(file, sim), File.read!(file)} end)
      |> Artifact.id()

    %{
      git_revision: String.trim(revision),
      simulator_source: source_digest,
      native_source: Artifact.digest(File.read!(Path.join(__DIR__, "native.ex"))),
      lock_sha256: __DIR__ |> Path.join("../../mix.lock") |> File.read!() |> Artifact.digest(),
      elixir: System.version(),
      otp: List.to_string(:erlang.system_info(:otp_release))
    }
  end

  def feature_source do
    sim = Path.expand("../../../sim/crates/spire_core/src", __DIR__)

    ~w(features.rs run_features.rs tensor.rs)
    |> Enum.map(&{&1, File.read!(Path.join(sim, &1))})
    |> Artifact.id()
  end
end
