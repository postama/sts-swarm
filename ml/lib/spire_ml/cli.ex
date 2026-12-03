defmodule SpireML.CLI do
  @moduledoc false
  alias SpireML.{Benchmark, Dataset, Experiment, Manifest}
  @switches [manifest: :string, root: :string, dataset: :string, training: :string]

  def run(command, args) do
    Mix.Task.run("app.start")
    {options, rest} = OptionParser.parse!(args, strict: @switches)
    if rest != [], do: Mix.raise("unexpected arguments: #{Enum.join(rest, " ")}")

    spec = Manifest.load!(Keyword.get(options, :manifest, "experiments/phase0.v1.json"))
    root = Keyword.get(options, :root, "artifacts")

    result =
      case command do
        :dataset -> Dataset.generate(spec["dataset"], root, Manifest.provenance())
        :bench -> Benchmark.run(spec["benchmark"], root, Manifest.provenance())
        :train -> Experiment.train(spec, root, required!(options, :dataset))
        :eval -> Experiment.evaluate(spec, root, required!(options, :training))
      end

    IO.inspect(result, limit: :infinity, printable_limit: :infinity)
  end

  defp required!(options, name),
    do: options[name] || Mix.raise("provide --#{name} ARTIFACT_SHA256")
end
