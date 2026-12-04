defmodule SpireSwarm.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = if Popcorn.JS.available?(), do: [SpireSwarm.Worker], else: []
    Supervisor.start_link(children, strategy: :one_for_one)
  end
end
