defmodule SpireML.Manifest do
  @moduledoc "Reads the local experiment manifest and pins it to the simulator and dependency graph."
  alias SpireML.Artifact

  def load!(path) do
    %{"version" => 1, "dataset" => %{"version" => 1, "splits" => splits}} =
      spec =
      path |> File.read!() |> :json.decode()

    validate_splits!(splits)
    spec
  end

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
      scenario_source: source_id(~w(scenario rollout dataset)),
      lock_sha256: __DIR__ |> Path.join("../../mix.lock") |> File.read!() |> Artifact.digest(),
      elixir: System.version(),
      otp: List.to_string(:erlang.system_info(:otp_release))
    }
  end

  def compatible?(recorded) do
    Map.delete(recorded, :git_revision) == Map.delete(provenance(), :git_revision)
  end

  def training_source do
    Artifact.id({source_id(~w(encoder model experiment)), feature_source()})
  end

  def feature_source do
    __DIR__
    |> Path.join("../../portable/spire_tactical/features.ex")
    |> File.read!()
    |> Artifact.digest()
  end

  defp source_id(modules) do
    modules
    |> Enum.map(fn module -> {module, File.read!(Path.join(__DIR__, module <> ".ex"))} end)
    |> Artifact.id()
  end

  defp validate_splits!(splits) do
    ranges =
      splits
      |> Enum.map(fn {_name, %{"seeds" => [first, last]}} ->
        unless is_integer(first) and is_integer(last) and first >= 0 and last >= first,
          do: raise(ArgumentError, "invalid dataset seed interval")

        {first, last}
      end)
      |> Enum.sort()

    unless Enum.chunk_every(ranges, 2, 1, :discard)
           |> Enum.all?(fn [{_, last}, {first, _}] -> last < first end) do
      raise ArgumentError, "dataset seed intervals overlap"
    end
  end
end
