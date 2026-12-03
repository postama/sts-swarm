defmodule Mix.Tasks.Spire.Bench do
  use Mix.Task
  @shortdoc "Runs the Phase 0 bench command"

  @impl Mix.Task
  def run(args), do: SpireML.CLI.run(:bench, args)
end
