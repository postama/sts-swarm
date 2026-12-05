defmodule Mix.Tasks.Spire.Tactical do
  use Mix.Task
  @shortdoc "Train and evaluate a seeded combat policy/value agent"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    {options, []} =
      OptionParser.parse!(args,
        strict: [manifest: :string, root: :string, checkpoint: :string, suite: :string]
      )

    spec =
      options
      |> Keyword.get(:manifest, "experiments/tactical.v4.json")
      |> File.read!()
      |> :json.decode()

    root = Keyword.get(options, :root, "artifacts")

    result =
      case options[:checkpoint] do
        nil ->
          if options[:suite], do: Mix.raise("--suite requires --checkpoint")
          SpireML.Tactical.Experiment.run(spec, root)

        checkpoint ->
          SpireML.Tactical.Experiment.evaluate_checkpoint(
            spec,
            root,
            checkpoint,
            suites(options[:suite])
          )
      end

    IO.inspect(result, limit: :infinity, printable_limit: :infinity)
  end

  defp suites(nil), do: SpireML.Tactical.Benchmark.suites()
  defp suites("lethal"), do: [:lethal]
  defp suites("tradeoff"), do: [:tradeoff]
  defp suites("act_one"), do: [:act_one]
  defp suites(other), do: Mix.raise("unknown tactical suite #{inspect(other)}")
end
