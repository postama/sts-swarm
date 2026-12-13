defmodule SpireSwarm.PeerSupervisor do
  @moduledoc """
  DynamicSupervisor owning per-peer `SpireSwarm.Peer` processes.
  """

  use DynamicSupervisor

  @default_name :spire_swarm_peer_supervisor

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    DynamicSupervisor.start_link(__MODULE__, init_opts, name: name)
  end

  def start_peer(supervisor \\ @default_name, peer_opts) do
    spec = %{
      id: {SpireSwarm.Peer, Keyword.fetch!(peer_opts, :remote_id)},
      start: {SpireSwarm.Peer, :start_link, [peer_opts]},
      restart: :temporary
    }

    DynamicSupervisor.start_child(supervisor, spec)
  end

  def stop_peer(supervisor \\ @default_name, pid) when is_pid(pid) do
    DynamicSupervisor.terminate_child(supervisor, pid)
  end

  @impl true
  def init(_opts) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end
end
