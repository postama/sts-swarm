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
  alias SpireSwarm.Launch
  alias SpireSwarm.Mesh
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Scheduler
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
       mesh: nil,
       mesh_id: nil,
       scheduler: nil,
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

  def handle_call(:memory_stats, _from, state) do
    {:reply, collect_memory_stats(), state}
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

  def handle_call(["inspect_final_panel", series_id, opts], _from, state) do
    runs = launch_runs(state.replica)
    series = latest_series_manifest(series_id, runs)
    checkpoints = Launch.compatible_final_checkpoints(series, runs, opts["learnedModels"] || [])
    selected = opts["checkpoints"] || %{}
    panel = opts["panel"] || %{}

    {:reply,
     %{
       "checkpoints" => checkpoints,
       "suggestedStartSeed" =>
         Launch.suggested_final_start_seed(series_id, panel["eval_runs"] || 8, runs),
       "coverage" => Launch.final_panel_coverage(series_id, panel, runs, selected),
       "issue" => Launch.final_panel_issue(series_id, panel, runs, selected),
       "conflict" =>
         Launch.final_panel_conflict(
           opts["record"] || %{},
           opts["baselineEntry"],
           opts["candidateEntry"]
         )
     }, state}
  end

  def handle_call(["validate_final_panel_reservation", series_id, panel], _from, state) do
    runs = launch_runs(state.replica)

    reply =
      if is_nil(latest_series_manifest(series_id, runs)) do
        %{
          "ok" => false,
          "error" => "SERIES_INCOMPLETE",
          "message" => "Series training manifests are unavailable."
        }
      else
        case Launch.final_panel_issue(series_id, panel, runs) do
          nil ->
            %{"ok" => true}

          {field, message} ->
            %{
              "ok" => false,
              "error" => "INVALID_FINAL_PANEL",
              "field" => field,
              "message" => message
            }
        end
      end

    {:reply, reply, state}
  end

  def handle_call(
        [
          "prepare_final_comparison",
          series_id,
          panel,
          baseline_revision,
          candidate_revision,
          engine_version
        ],
        _from,
        state
      ) do
    runs = launch_runs(state.replica)
    series = latest_series_manifest(series_id, runs)
    checkpoints = Launch.compatible_final_checkpoints(series, runs, Launch.learned_models(runs))
    baseline = Enum.find(checkpoints, &(&1["digest"] == baseline_revision))
    candidate = Enum.find(checkpoints, &(&1["digest"] == candidate_revision))

    issue =
      Launch.final_panel_issue(series_id, panel, runs, %{
        "baseline" => baseline_revision,
        "candidate" => candidate_revision
      })

    cond do
      is_nil(series) ->
        {:reply, %{"ok" => false, "error" => "SERIES_INCOMPLETE"}, state}

      is_nil(baseline) or is_nil(candidate) or baseline_revision == candidate_revision ->
        {:reply, %{"ok" => false, "error" => "CHECKPOINT_UNAVAILABLE"}, state}

      issue ->
        {:reply,
         %{
           "ok" => false,
           "error" => "INVALID_FINAL_PANEL",
           "field" => elem(issue, 0),
           "message" => elem(issue, 1)
         }, state}

      true ->
        manifests =
          Launch.prepare_final_eval_manifests(
            series,
            panel,
            Map.put(baseline, "model_revision", baseline_revision),
            Map.put(candidate, "model_revision", candidate_revision),
            engine_version
          )

        coverage =
          Launch.final_panel_coverage(series_id, panel, runs, %{
            "baseline" => baseline_revision,
            "candidate" => candidate_revision
          })

        {:reply,
         %{
           "ok" => true,
           "baseline" => baseline,
           "candidate" => candidate,
           "manifests" => manifests,
           "coverage" => coverage
         }, state}
    end
  end

  def handle_call(["plan_final_reconciliation", record, engine_version], _from, state) do
    runs = launch_runs(state.replica)
    series = latest_series_manifest(record["series_id"], runs)

    {:reply,
     Launch.plan_final_reconciliation(
       record,
       series,
       final_eval_entries(record["series_id"], runs),
       engine_version
     ), state}
  end

  def handle_call(["final_panel_conflicts", panels], _from, state) do
    runs = launch_runs(state.replica)

    conflicts =
      Map.new(panels, fn {series_id, record} ->
        entries = final_eval_entries(series_id, runs)

        {series_id,
         Launch.final_panel_conflict(record, entries["baseline"], entries["candidate"])}
      end)
      |> Map.reject(fn {_series, conflict} -> is_nil(conflict) end)

    {:reply, conflicts, state}
  end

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
    coverage =
      state.replica
      |> Replica.list_manifests()
      |> Enum.map(&Map.from_struct/1)
      |> Enum.map(& &1.manifest)
      |> Enum.filter(&(&1["phase"] == "train"))
      |> Enum.reduce(%{}, fn manifest, acc ->
        config =
          Map.take(manifest, [
            "start_seed",
            "chunk_count",
            "rounds",
            "round",
            "eval_runs",
            "eval_start_seed",
            "launch_mode",
            "parent_model_revision"
          ])

        Map.put(
          acc,
          manifest["series_id"],
          Launch.held_out_seed_coverage(config, launch_runs(state.replica))
        )
      end)

    {:reply, coverage, state}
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

  def handle_call(["prepare_admin", type, body, room], _from, state) do
    handle_call(["prepare_admin", type, body, room, nil], self(), state)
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
    {:ok, %{broadcasted: broadcasted, busy_count: count}} =
      Scheduler.complete_slot(pid, slot, manifest_id, chunk_index, digest, summary)

    {:reply, %{"ok" => true, "broadcasted" => broadcasted, "busy_count" => count}, state}
  end

  def handle_call(["scheduler_slot_complete" | _args], _from, state) do
    {:reply, %{"ok" => false, "broadcasted" => false, "busy_count" => 0}, state}
  end

  def handle_call(["mesh_open", config], _from, state) when is_map(config) do
    if state.mesh && Process.alive?(state.mesh) do
      GenServer.stop(state.mesh, :normal)
    end

    {:ok, hello} = Protocol.wire_message("hello", config["hello"])

    on_event = fn
      {:mesh_state, snap} ->
        SpireSwarm.Session.set_flags(%{has_compute_peers: snap["computePeers"] != []})
        Transport.send_event(%{"event" => "mesh_state", "state" => snap})

      {:mesh_sync_batch, remote_id} ->
        Transport.send_event(%{"event" => "mesh_sync_batch", "remote_id" => remote_id})

      {:mesh_peer_ready, remote_id} ->
        Transport.send_event(%{"event" => "mesh_peer_ready", "remote_id" => remote_id})

      {:mesh_peer_closed, remote_id} ->
        Transport.send_event(%{"event" => "mesh_peer_closed", "remote_id" => remote_id})

      {:mesh_engine_update, version, from, updating?} ->
        Transport.send_event(%{
          "event" => "mesh_engine_update",
          "engine_version" => version,
          "from" => from,
          "updating" => updating?
        })

      {:mesh_engine_mismatch, remote_id} ->
        Transport.send_event(%{"event" => "mesh_engine_mismatch", "remote_id" => remote_id})

      {:mesh_reconnected, _peer_id} ->
        Transport.send_event(%{"event" => "mesh_reconnected"})

      {:mesh_locked} ->
        Transport.send_event(%{"event" => "mesh_locked"})

      _ ->
        :ok
    end

    {:ok, pid} =
      Mesh.start_link(
        peer_id: config["peer_id"],
        url: config["url"],
        hello: hello,
        replica: state.replica,
        ice_servers: Map.get(config, "ice_servers", []),
        on_event: on_event
      )

    {:reply, %{"ok" => true}, %{state | mesh: pid, mesh_id: config["mesh_id"]}}
  end

  def handle_call(["mesh_close", mesh_id], _from, state) do
    if state.mesh_id == mesh_id do
      if state.mesh && Process.alive?(state.mesh) do
        GenServer.stop(state.mesh, :normal)
      end

      {:reply, %{"ok" => true}, %{state | mesh: nil, mesh_id: nil}}
    else
      {:reply, %{"ok" => true}, state}
    end
  end

  def handle_call(["mesh_close"], _from, state) do
    if state.mesh && Process.alive?(state.mesh) do
      GenServer.stop(state.mesh, :normal)
    end

    {:reply, %{"ok" => true}, %{state | mesh: nil, mesh_id: nil}}
  end

  def handle_call(["mesh_flush"], _from, state) do
    if state.mesh && Process.alive?(state.mesh), do: :ok = Mesh.flush(state.mesh)
    {:reply, %{"ok" => true}, state}
  end

  @impl true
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

  def handle_cast(["mesh_announce_engine_update", version, updating?], %{mesh: pid} = state)
      when is_pid(pid) do
    Mesh.announce_engine_update(pid, version, updating?)
    {:noreply, state}
  end

  def handle_cast(["mesh_publish_presence", rates], %{mesh: pid} = state) when is_pid(pid) do
    Mesh.publish_presence(pid, rates)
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

  defp latest_series_manifest(series_id, runs) do
    runs
    |> Enum.filter(
      &((&1["manifest"] || %{})["series_id"] == series_id and
          (&1["manifest"] || %{})["phase"] == "train")
    )
    |> Enum.max_by(&get_in(&1, ["manifest", "round"]), fn -> nil end)
    |> case do
      nil -> nil
      entry -> entry["manifest"]
    end
  end

  defp final_eval_entries(series_id, runs) do
    runs
    |> Enum.filter(
      &((&1["manifest"] || %{})["series_id"] == series_id and
          (&1["manifest"] || %{})["eval_panel"] == "final")
    )
    |> Map.new(fn entry -> {entry["manifest"]["eval_role"], entry} end)
  end

  defp launch_runs(replica) do
    replica
    |> Replica.list_manifests()
    |> Enum.map(fn entry ->
      entry = Map.from_struct(entry)

      %{
        "manifest" => entry.manifest,
        "training" => entry.training,
        "lifecycle" => entry.lifecycle,
        "result_count" => entry.result_count
      }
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
end
