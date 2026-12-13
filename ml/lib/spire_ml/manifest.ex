defmodule SpireML.Manifest do
  @moduledoc "Records the Rust simulator and source provenance of local experiments."
  alias SpireML.Artifact

  def provenance do
    {revision, 0} = System.cmd("git", ["rev-parse", "HEAD"])
    rust = Path.expand("../../../rust", __DIR__)

    source_files =
      (Path.wildcard(Path.join(rust, "crates/{spire_core,spire_nif}/src/**/*.rs")) ++
         [
           Path.join(rust, "Cargo.toml"),
           Path.join(rust, "Cargo.lock"),
           Path.join(rust, "data/board_game_catalog.json")
         ])
      |> Enum.sort()

    source_digest =
      source_files
      |> Enum.map(fn file -> {Path.relative_to(file, rust), File.read!(file)} end)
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
    rust = Path.expand("../../../rust/crates/spire_core/src", __DIR__)

    ~w(features.rs run_features.rs tensor.rs)
    |> Enum.map(&{&1, File.read!(Path.join(rust, &1))})
    |> Artifact.id()
  end
end
