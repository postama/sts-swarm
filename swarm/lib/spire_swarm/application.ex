defmodule SpireSwarm.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {SpireSwarm.Replica, emit: &project_replica_event/1},
      SpireSwarm.PeerSupervisor,
      SpireSwarm.BlobCoordinator,
      SpireSwarm.Session,
      SpireSwarm.RoundWatch,
      SpireSwarm.EngineUpdate,
      SpireSwarm.Control
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: SpireSwarm.Supervisor)
  end

  defp project_replica_event(%{"event" => "gradient_batch_ready", "manifest_id" => id}) do
    GenServer.cast(:spire_swarm_control, [
      "scheduler_model_ready",
      id,
      System.system_time(:millisecond)
    ])
  end

  defp project_replica_event(%{"event" => "gradient_result_ready"} = event) do
    GenServer.cast(:spire_swarm_session, {:gradient_event, event})
  end

  defp project_replica_event(%{"event" => "gradient_batch_expired"} = event) do
    GenServer.cast(:spire_swarm_session, {:gradient_event, event})
    SpireSwarm.Transport.send_event(event)
  end

  defp project_replica_event(%{"event" => "replica_changes"} = event) do
    SpireSwarm.RoundWatch.replica_changed()
    SpireSwarm.Transport.send_event(event)
  end

  defp project_replica_event(event), do: SpireSwarm.Transport.send_event(event)
end
