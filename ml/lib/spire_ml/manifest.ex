defmodule SpireML.Manifest do
  @moduledoc "Records the simulator and source provenance of local experiments."
  alias SpireML.Artifact

  def provenance do
    {revision, 0} = System.cmd("git", ["rev-parse", "HEAD"])
    simulator = Path.expand("../../../elixir", __DIR__)

    source_digest =
      [Path.join(simulator, "mix.exs") | Path.wildcard(Path.join(simulator, "lib/**/*.ex"))]
      |> Enum.map(fn file -> {Path.relative_to(file, simulator), File.read!(file)} end)
      |> Artifact.id()

    %{
      git_revision: String.trim(revision),
      simulator_source: source_digest,
      scenario_source: Artifact.digest(File.read!(Path.join(__DIR__, "scenario.ex"))),
      lock_sha256: __DIR__ |> Path.join("../../mix.lock") |> File.read!() |> Artifact.digest(),
      elixir: System.version(),
      otp: List.to_string(:erlang.system_info(:otp_release))
    }
  end

  def feature_source do
    __DIR__
    |> Path.join("../../portable/spire_tactical/features.ex")
    |> File.read!()
    |> Artifact.digest()
  end
end
