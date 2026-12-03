defmodule Mix.Tasks.Spire.Strategic do
  use Mix.Task
  @shortdoc "Co-train and evaluate the Tactical and Strategic campaign agents"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    {options, []} =
      OptionParser.parse!(args,
        strict: [
          manifest: :string,
          root: :string,
          smoke: :boolean,
          strategic_checkpoint: :string,
          tactical_checkpoint: :string
        ]
      )

    spec =
      options
      |> Keyword.get(:manifest, "experiments/strategic.v1.json")
      |> File.read!()
      |> :json.decode()

    spec = if options[:smoke], do: smoke(spec), else: spec

    result =
      SpireML.Strategic.run(
        spec,
        Keyword.get(options, :root, "artifacts"),
        Keyword.take(options, [:strategic_checkpoint, :tactical_checkpoint])
      )

    IO.inspect(result, limit: :infinity, printable_limit: :infinity)
  end

  defp smoke(spec) do
    spec
    |> Map.update!(
      "training_seeds",
      &Enum.map(Enum.take(&1, 2), fn [first, _] -> [first, first] end)
    )
    |> Map.update!("evaluation_seeds", fn [first, _] -> [first, first] end)
    |> Map.update!(
      "models",
      &Map.new(&1, fn {name, model} -> {name, Map.put(model, "epochs", 1)} end)
    )
    |> put_in(["training_search", "simulations"], 1)
    |> put_in(["evaluation_search", "simulations"], 1)
    |> Map.put("workers", 1)
  end
end
