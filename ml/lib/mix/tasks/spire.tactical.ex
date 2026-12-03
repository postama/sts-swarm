defmodule Mix.Tasks.Spire.Tactical do
  use Mix.Task
  @shortdoc "Train and evaluate a seeded combat policy/value agent"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")
    {options, []} = OptionParser.parse!(args, strict: [manifest: :string, root: :string])

    spec =
      options
      |> Keyword.get(:manifest, "experiments/tactical.v1.json")
      |> File.read!()
      |> :json.decode()

    result = SpireML.Tactical.Experiment.run(spec, Keyword.get(options, :root, "artifacts"))
    IO.inspect(result, limit: :infinity, printable_limit: :infinity)
  end
end
