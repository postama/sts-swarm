defmodule Mix.Tasks.Spire.Eval do
  use Mix.Task
  @shortdoc "Runs the Phase 0 eval command"

  @impl Mix.Task
  def run(args), do: SpireML.CLI.run(:eval, args)
end
