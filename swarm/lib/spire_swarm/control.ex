defmodule SpireSwarm.Control do
  @moduledoc """
  Root control-plane GenServer reachable from JavaScript via `Popcorn.Proxy`
  as `:spire_swarm_control`.

  Bridges browser calls into `SpireSwarm.Protocol`, `SpireSwarm.Replica`,
  `SpireSwarm.Mesh`, `SpireSwarm.Scheduler`, and `SpireSwarm.BlobCoordinator`,
  and pushes throttled state/event notifications back to the UI via
  `SpireSwarm.Transport.send_event/1`.
  """

  use GenServer

  alias SpireSwarm.EngineVersion
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Transport

  @default_name :spire_swarm_control

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    GenServer.start_link(__MODULE__, init_opts, name: name)
  end

  @impl true
  def init(opts) do
    replica = Keyword.get(opts, :replica, :spire_swarm_replica)

    {:ok,
     %{
       replica: replica,
       started_at: System.monotonic_time(:millisecond)
     }}
  end

  @impl true
  def handle_call(:engine_version, _from, state) do
    {:reply, EngineVersion.version(), state}
  end

  def handle_call(:ping, _from, state) do
    {:reply, :pong, state}
  end

  def handle_call(:status, _from, state) do
    {:reply,
     %{
       "engine_version" => EngineVersion.version(),
       "otp_release" => List.to_string(:erlang.system_info(:otp_release)),
       "manifest_count" => length(Replica.list_manifests(state.replica))
     }, state}
  end

  def handle_call(["configure_replica", room, public_hex, engine_version], _from, state) do
    case Protocol.pin_authority(room, public_hex) do
      {:ok, authority} ->
        :ok = Replica.configure(state.replica, authority, engine_version)
        {:reply, %{"ok" => true}, state}

      {:error, reason} ->
        {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  def handle_call(["apply_message", message, now_ms], _from, state) do
    case Replica.apply_message(state.replica, message, now_ms) do
      {:ok, outcome} ->
        {:reply, %{"ok" => true, "outcome" => Atom.to_string(outcome)}, state}

      {:error, reason} ->
        {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  def handle_call(["inventory"], _from, state) do
    {:reply, Replica.inventory(state.replica), state}
  end

  def handle_call(["delta", sync_message], _from, state) do
    case Replica.delta(state.replica, sync_message) do
      {:ok, messages} ->
        {:reply, %{"ok" => true, "messages" => messages}, state}

      {:error, reason} ->
        {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  def handle_call(["leases", manifest_id, now_ms], _from, state) do
    {:reply, Replica.leases(state.replica, manifest_id, now_ms), state}
  end

  def handle_call(["available", manifest_id, chunk_index, now_ms], _from, state) do
    {:reply, Replica.available?(state.replica, manifest_id, chunk_index, now_ms), state}
  end

  def handle_call(["validate", message], _from, state) do
    case Protocol.validate(message) do
      {:ok, valid} -> {:reply, %{"ok" => true, "message" => valid}, state}
      {:error, reason} -> {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  @impl true
  def handle_cast({:emit, payload}, state) do
    Transport.send_event(payload)
    {:noreply, state}
  end
end
