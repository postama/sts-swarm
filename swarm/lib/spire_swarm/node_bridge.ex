defmodule SpireSwarm.NodeBridge do
  @moduledoc false

  alias SpireSwarm.Control
  alias SpireSwarm.Replica

  def loop do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, control} = Control.start_link(name: nil, replica: replica)
    serve(control)
  end

  defp serve(control) do
    case IO.gets("") do
      :eof ->
        :ok

      line ->
        response =
          case JSON.decode(line) do
            {:ok, ["ping"]} -> GenServer.call(control, :ping, :infinity)
            {:ok, ["status"]} -> GenServer.call(control, :status, :infinity)
            {:ok, request} -> GenServer.call(control, request, :infinity)
            {:error, _} -> %{"ok" => false, "error" => "invalid_json"}
          end

        IO.puts(JSON.encode!(response))
        serve(control)
    end
  end
end
