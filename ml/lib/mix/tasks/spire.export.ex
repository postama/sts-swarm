defmodule Mix.Tasks.Spire.Export do
  use Mix.Task
  @shortdoc "Export immutable Tactical ONNX and training weights with CPU EXLA fixtures"

  @impl Mix.Task
  def run(args) do
    {options, []} =
      OptionParser.parse!(args,
        strict: [checkpoint: :string, out: :string, root: :string, store: :string]
      )

    checkpoint = options[:checkpoint] || Mix.raise("--checkpoint CHECKPOINT_SHA256 is required")
    out = options[:out] || Mix.raise("--out DIR is required")

    Mix.Task.run("app.start")
    result = SpireML.Export.run(checkpoint, out, Keyword.take(options, [:root]))

    if options[:store] do
      SpireML.SwarmStore.open(options[:store]) |> SpireML.SwarmStore.publish_model(result)
    end

    Mix.shell().info("Tactical bundle #{Path.expand(result.path)}")
  end
end
