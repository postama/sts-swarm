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

  alias SpireSwarm.EngineUpdate
  alias SpireSwarm.EngineVersion
  alias SpireSwarm.BlobCoordinator
  alias SpireSwarm.Launch
  alias SpireSwarm.Mesh
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Scheduler
  alias SpireSwarm.RoundWatch
  alias SpireSwarm.Transport

  @default_name :spire_swarm_control

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    GenServer.start_link(__MODULE__, init_opts, name: name)
  end

  @impl true
  def init(opts) do
    replica = Keyword.get(opts, :replica, :spire_swarm_replica)
    blob_coordinator = Keyword.get(opts, :blob_coordinator, :spire_swarm_blob_coordinator)
    mesh_start_fun = Keyword.get(opts, :mesh_start_fun, &Mesh.start_link/1)

    {:ok,
     %{
       replica: replica,
       blob_coordinator: blob_coordinator,
       mesh_start_fun: mesh_start_fun,
       mesh: nil,
       mesh_id: nil,
       scheduler: nil,
       engine_update: Keyword.get(opts, :engine_update, :spire_swarm_engine_update),
       round_watch: Keyword.get(opts, :round_watch, :spire_swarm_round_watch),
       mesh_synced?: false,
       mesh_connected?: false,
       last_mesh_state: nil,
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
       "manifest_count" => Replica.manifest_count(state.replica),
       "protocol" => Protocol.constants()
     }, state}
  end

  def handle_call(["memory_stats"], _from, state) do
    {:reply, collect_memory_stats(), state}
  end

  def handle_call(["configure_replica", room, public_hex, engine_version], _from, state) do
    case Protocol.pin_authority(room, public_hex) do
      {:ok, authority} ->
        :ok = Replica.configure(state.replica, authority, engine_version)
        RoundWatch.replica_changed(state.round_watch)
        {:reply, %{"ok" => true}, state}

      {:error, reason} ->
        {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  def handle_call(["apply_message", message, now_ms], from, state) do
    handle_call(["apply_message", message, now_ms, "live"], from, state)
  end

  def handle_call(["apply_message", message, now_ms, source], _from, state)
      when source in ["live", "durable", "restore"] do
    case Replica.apply_message(state.replica, message, now_ms, source) do
      {:ok, outcome} ->
        {:reply, %{"ok" => true, "outcome" => Atom.to_string(outcome)}, state}

      {:error, reason} ->
        {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  def handle_call(["inventory"], _from, state) do
    {:reply, Replica.inventory(state.replica), state}
  end

  def handle_call(["leases", manifest_id, now_ms], _from, state) do
    {:reply, Replica.leases(state.replica, manifest_id, now_ms), state}
  end

  def handle_call(["round_progress", series_id, round], _from, state) do
    case RoundWatch.progress(state.round_watch, series_id, round) do
      %{"error" => reason} -> {:reply, %{"ok" => false, "error" => reason}, state}
      progress -> {:reply, %{"ok" => true, "progress" => progress}, state}
    end
  end

  def handle_call(["round_watch_start", opts], _from, state) when is_map(opts),
    do: {:reply, RoundWatch.start_watch(state.round_watch, opts), state}

  def handle_call(["round_watch_cancel", id, reason], _from, state),
    do: {:reply, RoundWatch.cancel(state.round_watch, id, reason), state}

  def handle_call(["round_watch_cancel", id], _from, state),
    do: {:reply, RoundWatch.cancel(state.round_watch, id), state}

  def handle_call(["round_watch_connectivity", connectivity], _from, state),
    do:
      (
        RoundWatch.connectivity(state.round_watch, connectivity)
        {:reply, %{"ok" => true}, state}
      )

  def handle_call(["inspect_final_panel", series, opts], _from, state),
    do: {:reply, Launch.inspect_final_panel(series, opts, launch_runs(state.replica)), state}

  def handle_call(["validate_final_panel_reservation", series, panel], _from, state),
    do:
      {:reply, Launch.validate_final_panel_reservation(series, panel, launch_runs(state.replica)),
       state}

  def handle_call(
        ["prepare_final_comparison", series, panel, baseline, candidate, engine],
        _from,
        state
      ),
      do:
        {:reply,
         Launch.prepare_final_comparison(
           series,
           panel,
           baseline,
           candidate,
           engine,
           launch_runs(state.replica)
         ), state}

  def handle_call(["plan_final_reconciliation", record, engine], _from, state),
    do:
      {:reply, Launch.plan_final_reconciliation(record, launch_runs(state.replica), engine),
       state}

  def handle_call(["final_panel_conflicts", panels], _from, state),
    do: {:reply, Launch.final_panel_conflicts(panels, launch_runs(state.replica)), state}

  def handle_call(
        ["prepare_extension", series_id, extra_rounds, reserved_panel, opts],
        _from,
        state
      ) do
    reply =
      case Launch.prepare_extension(
             series_id,
             extra_rounds,
             reserved_panel,
             launch_runs(state.replica),
             opts
           ) do
        {:ok, manifest} -> %{"ok" => true, "manifest" => manifest}
        {:error, error} -> %{"ok" => false, "error" => error}
      end

    {:reply, reply, state}
  end

  def handle_call(["preview_launch", opts], _from, state) do
    opts = Map.put(opts, "experiments", launch_runs(state.replica))

    reply =
      case Launch.build_launch_preview(opts) do
        {:ok, preview} -> %{"ok" => true, "preview" => preview}
        {:error, error} -> %{"ok" => false, "error" => error}
      end

    {:reply, reply, state}
  end

  def handle_call(["resolve_launch_proposal", opts], _from, state) do
    opts = Map.put(opts, "experiments", launch_runs(state.replica))

    reply =
      case Launch.resolve_launch_proposal(opts) do
        {:ok, proposal} -> %{"ok" => true, "proposal" => proposal}
        {:error, error} -> %{"ok" => false, "error" => error}
      end

    {:reply, reply, state}
  end

  def handle_call(["held_out_seed_coverage", config], _from, state) do
    {:reply, Launch.held_out_seed_coverage(config, launch_runs(state.replica)), state}
  end

  def handle_call(["series_held_out_coverage"], _from, state) do
    {:reply, Launch.series_held_out_coverage(launch_runs(state.replica)), state}
  end

  def handle_call(["validate_launch", config], _from, state) do
    result = Launch.launch_issue(config, launch_runs(state.replica))

    {:reply,
     if(result,
       do: %{"ok" => false, "field" => elem(result, 0), "message" => elem(result, 1)},
       else: %{"ok" => true}
     ), state}
  end

  def handle_call(["validate_launch_config", raw], _from, state) do
    reply = launch_config_reply(raw, nil)
    {:reply, reply, state}
  end

  def handle_call(["validate_launch_config", raw, series_id], _from, state) do
    reply = launch_config_reply(raw, series_id)
    {:reply, reply, state}
  end

  def handle_call(["wire_message", type, body], _from, state) do
    reply =
      case Protocol.wire_message(type, body) do
        {:ok, message} -> %{"ok" => true, "message" => message}
        {:error, reason} -> %{"ok" => false, "error" => Atom.to_string(reason)}
      end

    {:reply, reply, state}
  end

  def handle_call(["prepare_admin", type, body, room, now_ms], _from, state) do
    reply =
      case Protocol.prepare_admin(type, body, room, now_ms) do
        {:ok, %{message: message, payload: payload}} ->
          %{"ok" => true, "message" => message, "payload" => payload}

        {:error, reason} ->
          %{"ok" => false, "error" => Atom.to_string(reason)}
      end

    {:reply, reply, state}
  end

  def handle_call(["verify_admin", message, room, public_hex], _from, state) do
    reply =
      with {:ok, authority} <- Protocol.pin_authority(room, public_hex),
           :ok <- Protocol.verify_admin(message, authority) do
        %{"ok" => true}
      else
        {:error, reason} -> %{"ok" => false, "error" => Atom.to_string(reason)}
      end

    {:reply, reply, state}
  end

  def handle_call(["format_id", "round", series_id, round], _from, state) do
    {:reply, Protocol.round_id(series_id, round), state}
  end

  def handle_call(["format_id", "eval", series_id, round], _from, state) do
    {:reply, Protocol.eval_id(series_id, round), state}
  end

  def handle_call(["format_id", "final_eval", series_id, role], _from, state) do
    {:reply, Protocol.final_eval_id(series_id, role), state}
  end

  def handle_call(["validate", message], _from, state) do
    case Protocol.validate(message) do
      {:ok, valid} -> {:reply, %{"ok" => true, "message" => valid}, state}
      {:error, reason} -> {:reply, %{"ok" => false, "error" => Atom.to_string(reason)}, state}
    end
  end

  def handle_call(["scheduler_start", peer_id, engine_version, slot_count], _from, state) do
    if state.scheduler && Process.alive?(state.scheduler) do
      GenServer.stop(state.scheduler, :normal)
    end

    {:ok, pid} =
      Scheduler.start_link(
        peer_id: peer_id,
        engine_version: engine_version,
        slot_count: slot_count,
        replica: state.replica,
        driver: Scheduler.BrowserSlotDriver,
        clock_fun: fn -> System.system_time(:millisecond) end,
        broadcast_fun: fn msg ->
          Transport.send_event(%{"event" => "scheduler_broadcast", "message" => msg})
        end
      )

    if EngineUpdate.target_version(state.engine_update), do: Scheduler.drain(pid)
    {:reply, %{"ok" => true}, %{state | scheduler: pid}}
  end

  def handle_call(["scheduler_stop"], _from, state) do
    if state.scheduler && Process.alive?(state.scheduler) do
      GenServer.stop(state.scheduler, :normal)
    end

    {:reply, %{"ok" => true}, %{state | scheduler: nil}}
  end

  def handle_call(["scheduler_renew_leases", now_ms], _from, %{scheduler: pid} = state)
      when is_pid(pid) do
    renewed = Scheduler.renew_active_leases(pid, now_ms)
    {:reply, %{"ok" => true, "renewed" => renewed}, state}
  end

  def handle_call(["scheduler_renew_leases", _now_ms], _from, state) do
    {:reply, %{"ok" => false, "renewed" => 0}, state}
  end

  def handle_call(["scheduler_drain"], _from, state) do
    %{busy_count: count} =
      if state.scheduler, do: Scheduler.drain(state.scheduler), else: %{busy_count: 0}

    {:reply, %{"ok" => true, "draining" => true, "busy_count" => count}, state}
  end

  def handle_call(
        ["scheduler_slot_complete", slot, manifest_id, chunk_index, digest, summary],
        _from,
        %{scheduler: pid} = state
      )
      when is_pid(pid) do
    {:ok, %{broadcasted: broadcasted, busy_count: busy_count}} =
      Scheduler.complete_slot(pid, slot, manifest_id, chunk_index, digest, summary)

    count = if is_map(summary), do: Map.get(summary, "count"), else: nil

    if is_pid(state.mesh) and Process.alive?(state.mesh) and is_integer(count) and count > 0 do
      Mesh.record_completion(state.mesh, slot, count)
    end

    {:reply, %{"ok" => true, "broadcasted" => broadcasted, "busy_count" => busy_count}, state}
  end

  def handle_call(["scheduler_slot_complete" | _args], _from, state) do
    {:reply, %{"ok" => false, "broadcasted" => false, "busy_count" => 0}, state}
  end

  def handle_call(["mesh_open", config], _from, state) when is_map(config) do
    RoundWatch.connectivity(state.round_watch, "connecting")

    if state.mesh && Process.alive?(state.mesh) do
      Mesh.close(state.mesh)
    end

    BlobCoordinator.update_peers(state.blob_coordinator, [])

    {:ok, hello} = Protocol.wire_message("hello", config["hello"])
    control_pid = self()

    on_event = fn
      {:mesh_state, snap} ->
        SpireSwarm.Session.set_flags(%{has_compute_peers: snap["computePeers"] != []})
        GenServer.cast(control_pid, {:mesh_snapshot, snap})

        BlobCoordinator.update_peers(state.blob_coordinator, snap["ready"])
        Transport.send_event(%{"event" => "mesh_state", "state" => snap})

      {:mesh_sync_batch, remote_id} ->
        GenServer.cast(control_pid, :mesh_synced)
        Transport.send_event(%{"event" => "mesh_sync_batch", "remote_id" => remote_id})

      {:mesh_peer_ready, remote_id} ->
        Transport.send_event(%{"event" => "mesh_peer_ready", "remote_id" => remote_id})

      {:mesh_peer_closed, remote_id} ->
        BlobCoordinator.peer_disconnected(state.blob_coordinator, remote_id)
        Transport.send_event(%{"event" => "mesh_peer_closed", "remote_id" => remote_id})

      {:mesh_engine_update, version, _from, _updating?} ->
        EngineUpdate.notice(state.engine_update, version)

      {:mesh_engine_mismatch, _remote_id} ->
        GenServer.cast(control_pid, {:round_watch_connectivity, "engine_mismatch"})
        EngineUpdate.mismatch(state.engine_update)

      {:mesh_reconnected, _peer_id} ->
        EngineUpdate.reconnect(state.engine_update)

      {:mesh_locked} ->
        GenServer.cast(control_pid, {:round_watch_connectivity, "admission_rejected"})
        Transport.send_event(%{"event" => "mesh_locked"})

      _ ->
        :ok
    end

    {:ok, pid} =
      state.mesh_start_fun.(
        peer_id: config["peer_id"],
        url: config["url"],
        hello: hello,
        replica: state.replica,
        ice_servers: Map.get(config, "ice_servers", []),
        on_event: on_event
      )

    if target = EngineUpdate.target_version(state.engine_update),
      do: Mesh.announce_engine_update(pid, target)

    {:reply, %{"ok" => true},
     %{
       state
       | mesh: pid,
         mesh_id: config["mesh_id"],
         mesh_synced?: false,
         mesh_connected?: false,
         last_mesh_state: nil
     }}
  end

  def handle_call(["mesh_close", mesh_id], _from, state) do
    if state.mesh_id == mesh_id do
      if state.mesh && Process.alive?(state.mesh) do
        Mesh.close(state.mesh)
      end

      BlobCoordinator.update_peers(state.blob_coordinator, [])
      RoundWatch.connectivity(state.round_watch, "closed")

      {:reply, %{"ok" => true}, %{state | mesh: nil, mesh_id: nil}}
    else
      {:reply, %{"ok" => true}, state}
    end
  end

  def handle_call(["mesh_flush"], _from, state) do
    if state.mesh && Process.alive?(state.mesh), do: :ok = Mesh.flush(state.mesh)
    {:reply, %{"ok" => true}, state}
  end

  @impl true
  def handle_cast(:mesh_synced, state) do
    if state.last_mesh_state,
      do:
        RoundWatch.connectivity(state.round_watch, mesh_connectivity(state.last_mesh_state, true))

    {:noreply, %{state | mesh_synced?: true}}
  end

  def handle_cast({:round_watch_connectivity, value}, state) do
    RoundWatch.connectivity(state.round_watch, value)
    {:noreply, state}
  end

  def handle_cast({:mesh_snapshot, snap}, state) do
    RoundWatch.connectivity(
      state.round_watch,
      mesh_connectivity(snap, state.mesh_synced?, state.mesh_connected?)
    )

    {:noreply,
     %{
       state
       | last_mesh_state: snap,
         mesh_connected?:
           state.mesh_connected? or snap["joined"] == true or (snap["ready"] || []) != []
     }}
  end

  def handle_cast(
        ["scheduler_model_ready", manifest_id, started_at_ms],
        %{scheduler: pid} = state
      )
      when is_pid(pid) do
    Scheduler.mark_model_ready(pid, manifest_id, started_at_ms)
    {:noreply, state}
  end

  def handle_cast(["scheduler_update_peers", peer_ids], %{scheduler: pid} = state)
      when is_pid(pid) do
    Scheduler.update_peers(pid, peer_ids)
    {:noreply, state}
  end

  def handle_cast(["scheduler_wake"], %{scheduler: pid} = state) when is_pid(pid) do
    Scheduler.wake(pid)
    {:noreply, state}
  end

  def handle_cast(
        ["scheduler_slot_failed", slot, manifest_id, chunk_index, reason],
        %{scheduler: pid} = state
      )
      when is_pid(pid) do
    Scheduler.fail_slot(pid, slot, manifest_id, chunk_index, reason)
    {:noreply, state}
  end

  def handle_cast(["mesh_broadcast", message], %{mesh: pid} = state) when is_pid(pid) do
    Mesh.broadcast(pid, message)
    {:noreply, state}
  end

  def handle_cast({:engine_update_target, version}, state) do
    if is_pid(state.mesh) and Process.alive?(state.mesh),
      do: Mesh.announce_engine_update(state.mesh, version)

    if is_pid(state.scheduler) and Process.alive?(state.scheduler),
      do: Scheduler.drain(state.scheduler)

    {:noreply, state}
  end

  def handle_cast(["engine_update_initialize", version, auto_reload], state) do
    EngineUpdate.initialize(state.engine_update, version, auto_reload)
    {:noreply, state}
  end

  def handle_cast(["engine_update_fetch_result", token, version], state) do
    EngineUpdate.fetch_result(state.engine_update, token, version)
    {:noreply, state}
  end

  def handle_cast(["engine_update_drain_ready"], state) do
    EngineUpdate.drain_ready(state.engine_update)
    {:noreply, state}
  end

  def handle_cast(["engine_update_idle", idle?, closed?], state) do
    EngineUpdate.idle(state.engine_update, idle?, closed?)
    {:noreply, state}
  end

  def handle_cast(["engine_update_flush_result", idle?, closed?, attempt], state) do
    EngineUpdate.flush_result(state.engine_update, idle?, closed?, attempt)
    {:noreply, state}
  end

  def handle_cast(["engine_update_flush_failed", idle?, closed?], state) do
    EngineUpdate.flush_failed(state.engine_update, idle?, closed?)
    {:noreply, state}
  end

  def handle_cast(["engine_update_storage_result", ok?], state) do
    EngineUpdate.storage_result(state.engine_update, ok?)
    {:noreply, state}
  end

  def handle_cast(["mesh_publish_presence"], %{mesh: pid} = state) when is_pid(pid) do
    Mesh.publish_presence(pid)
    {:noreply, state}
  end

  def handle_cast({:emit, payload}, state) do
    Transport.send_event(payload)
    {:noreply, state}
  end

  def handle_cast(_ignored, state), do: {:noreply, state}

  defp collect_memory_stats do
    word_size = :erlang.system_info(:wordsize)

    memory =
      :erlang.memory()
      |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)

    top_processes =
      :erlang.processes()
      |> Enum.reduce([], fn pid, acc ->
        case :erlang.process_info(pid, [
               :registered_name,
               :dictionary,
               :heap_size,
               :total_heap_size,
               :message_queue_len
             ]) do
          nil ->
            acc

          info ->
            total_words = Keyword.get(info, :total_heap_size, 0)
            heap_words = Keyword.get(info, :heap_size, 0)
            qlen = Keyword.get(info, :message_queue_len, 0)

            name =
              case Keyword.get(info, :registered_name) do
                atom when is_atom(atom) and atom != [] ->
                  Atom.to_string(atom)

                _ ->
                  dict = Keyword.get(info, :dictionary, [])

                  case Keyword.get(dict, :"$initial_call") do
                    {mod, _fun, _arity} -> inspect(mod)
                    _ -> inspect(pid)
                  end
              end

            [
              %{
                "name" => name,
                "heap_bytes" => heap_words * word_size,
                "total_heap_bytes" => total_words * word_size,
                "message_queue_len" => qlen
              }
              | acc
            ]
        end
      end)
      |> Enum.sort_by(& &1["total_heap_bytes"], :desc)
      |> Enum.take(10)

    %{
      "ok" => true,
      "word_size" => word_size,
      "process_count" => :erlang.system_info(:process_count),
      "memory" => memory,
      "top_processes" => top_processes
    }
  end

  defp launch_runs(replica) do
    replica
    |> Replica.list_manifest_summaries()
    |> Enum.map(fn entry ->
      Map.new(entry, fn {key, value} -> {Atom.to_string(key), value} end)
    end)
  end

  defp launch_config_reply(raw, series_id) do
    case Launch.validate_cli_launch_config(raw) do
      {:ok, normalized, manifest} ->
        result = %{"ok" => true, "normalizedConfig" => normalized, "manifestConfig" => manifest}

        if is_binary(series_id),
          do: Map.put(result, "manifestId", Protocol.round_id(series_id, 1)),
          else: result

      {:error, error} ->
        %{
          "ok" => false,
          "error" => error["code"],
          "message" => error["message"],
          "details" => error["details"]
        }
    end
  end

  defp mesh_connectivity(snap, synced?, was_connected? \\ false) do
    joined = snap["joined"] == true
    ready = snap["ready"] || []

    cond do
      snap["engineMismatch"] == true -> "engine_mismatch"
      joined and ready != [] and synced? -> "synced"
      joined and ready != [] -> "connected_peers"
      not joined and ready != [] -> "direct_peers_only"
      not joined and was_connected? -> "disconnected"
      joined -> "relay_only"
      true -> "connecting"
    end
  end
end
