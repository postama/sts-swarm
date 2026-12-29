defmodule SpireSwarm.ControlTest do
  use ExUnit.Case, async: false

  @current String.duplicate("a", 64)
  @deployed String.duplicate("b", 64)

  alias SpireSwarm.Control
  alias SpireSwarm.BlobCoordinator
  alias SpireSwarm.EngineUpdate
  alias SpireSwarm.EngineVersion
  alias SpireSwarm.RoundWatch
  alias SpireSwarm.Session
  alias SpireSwarm.Scheduler
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Transport

  defmodule TestTransport do
    @behaviour SpireSwarm.Transport

    @impl true
    def run_js(code, args, _opts), do: {:ok, {:ran, code, args}}

    @impl true
    def send_event(payload) do
      if pid = Application.get_env(:spire_swarm, :test_transport_pid) do
        send(pid, {:transport_event, payload})
      end

      :ok
    end
  end

  defmodule MeshProbe do
    use GenServer

    def start_link(test_pid), do: GenServer.start_link(__MODULE__, test_pid)
    def init(test_pid), do: {:ok, test_pid}

    def handle_cast(message, test_pid) do
      send(test_pid, {:mesh_cast, message})
      {:noreply, test_pid}
    end
  end

  setup do
    previous = Application.get_env(:spire_swarm, :transport)
    Application.put_env(:spire_swarm, :transport, TestTransport)
    Application.put_env(:spire_swarm, :test_transport_pid, self())

    on_exit(fn ->
      if previous do
        Application.put_env(:spire_swarm, :transport, previous)
      else
        Application.delete_env(:spire_swarm, :transport)
      end

      Application.delete_env(:spire_swarm, :test_transport_pid)
    end)

    :ok
  end

  test "application starts registered :spire_swarm_control GenServer" do
    assert is_pid(GenServer.whereis(:spire_swarm_control))
    assert GenServer.call(:spire_swarm_control, :ping) == :pong
    assert GenServer.call(:spire_swarm_control, :engine_version) == EngineVersion.version()

    assert %{"engine_version" => _, "otp_release" => _, "protocol" => protocol} =
             GenServer.call(:spire_swarm_control, :status)

    assert protocol == Protocol.constants()
  end

  test "isolated control bridges progress, watch lifecycle, and mesh connectivity states" do
    test_pid = self()
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, round_watch} = RoundWatch.start_link(name: nil, replica: replica)
    {:ok, blobs} = BlobCoordinator.start_link(name: nil)
    {:ok, engine_update} = EngineUpdate.start_link(name: nil)

    mesh_start_fun = fn opts ->
      send(test_pid, {:mesh_callback, opts[:on_event]})
      Agent.start_link(fn -> opts[:on_event] end)
    end

    {:ok, ctrl} =
      Control.start_link(
        name: nil,
        replica: replica,
        round_watch: round_watch,
        blob_coordinator: blobs,
        engine_update: engine_update,
        mesh_start_fun: mesh_start_fun
      )

    {pub, _priv} = :crypto.generate_key(:eddsa, :ed25519)

    assert %{"ok" => true} =
             GenServer.call(ctrl, [
               "configure_replica",
               "watch-room",
               Base.encode16(pub, case: :lower),
               "engine"
             ])

    assert %{"ok" => true, "progress" => %{"seriesFound" => false, "round" => 1}} =
             GenServer.call(ctrl, ["round_progress", "watch-series", 1])

    assert %{"ok" => false, "error" => "invalid_params"} =
             GenServer.call(ctrl, ["round_progress", "  ", 0])

    config = %{
      "mesh_id" => "watch-mesh",
      "peer_id" => "local",
      "url" => "ws://localhost/room",
      "hello" => %{
        "peer_id" => "local",
        "runtime" => "control_plane",
        "workers" => 0,
        "engine_version" => "e"
      }
    }

    assert %{"ok" => true} = GenServer.call(ctrl, ["mesh_open", config])
    assert_receive {:mesh_callback, callback}

    get_connectivity = fn id ->
      assert %{"settled" => false, "watch" => watch} =
               GenServer.call(ctrl, [
                 "round_watch_start",
                 %{
                   "id" => id,
                   "seriesId" => "watch-series",
                   "round" => 1,
                   "kind" => "durable",
                   "timeoutMs" => 10_000
                 }
               ])

      assert %{"ok" => true, "watch" => %{"status" => "watch_canceled"}} =
               GenServer.call(ctrl, ["round_watch_cancel", id, "test"])

      watch["connectivity"]
    end

    assert get_connectivity.("opened") == "connecting"

    callback.({:mesh_state, %{"joined" => true, "ready" => [], "computePeers" => []}})
    assert get_connectivity.("relay") == "relay_only"

    assert %{"settled" => false} =
             GenServer.call(ctrl, [
               "round_watch_start",
               %{
                 "id" => "disconnect-wait",
                 "kind" => "interactive",
                 "seriesId" => "watch-series",
                 "round" => 1,
                 "timeoutMs" => 10_000
               }
             ])

    callback.({:mesh_state, %{"joined" => false, "ready" => [], "computePeers" => []}})

    assert_receive {:transport_event,
                    %{
                      "event" => "round_watch_event",
                      "watch" => %{
                        "id" => "disconnect-wait",
                        "status" => "disconnected",
                        "errorCode" => "DISCONNECTED"
                      }
                    }}

    callback.({:mesh_state, %{"joined" => true, "ready" => ["peer"], "computePeers" => []}})
    assert get_connectivity.("connected-peers") == "connected_peers"

    callback.({:mesh_state, %{"joined" => false, "ready" => ["peer"], "computePeers" => []}})
    assert get_connectivity.("direct") == "direct_peers_only"

    assert %{"settled" => false, "watch" => %{"connectivity" => "direct_peers_only"}} =
             GenServer.call(ctrl, [
               "round_watch_start",
               %{
                 "id" => "direct-wait",
                 "kind" => "interactive",
                 "seriesId" => "watch-series",
                 "round" => 1,
                 "timeoutMs" => 10_000
               }
             ])

    callback.({:mesh_state, %{"joined" => false, "ready" => ["peer"], "computePeers" => []}})

    refute_receive {:transport_event,
                    %{
                      "event" => "round_watch_event",
                      "watch" => %{"id" => "direct-wait", "status" => "disconnected"}
                    }},
                   20

    callback.({:mesh_sync_batch, "peer"})
    callback.({:mesh_state, %{"joined" => true, "ready" => ["peer"], "computePeers" => []}})
    assert get_connectivity.("synced") == "synced"

    callback.(
      {:mesh_state,
       %{"joined" => true, "ready" => ["peer"], "computePeers" => [], "engineMismatch" => true}}
    )

    assert get_connectivity.("mismatch") == "engine_mismatch"

    callback.({:mesh_engine_mismatch, "peer"})
    assert get_connectivity.("mismatch-callback") == "engine_mismatch"

    callback.({:mesh_locked})
    assert get_connectivity.("locked") == "admission_rejected"

    assert %{"ok" => true} = GenServer.call(ctrl, ["mesh_close", "watch-mesh"])
    assert get_connectivity.("closed") == "closed"

    GenServer.stop(ctrl)
    GenServer.stop(round_watch)
    GenServer.stop(replica)
    GenServer.stop(blobs)
    GenServer.stop(engine_update)
  end

  test "control process bridges replica configuration, message apply, and inventory/delta" do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica)

    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    pub_hex = Base.encode16(pub, case: :lower)

    assert %{"ok" => true} =
             GenServer.call(ctrl, ["configure_replica", "main", pub_hex, "eng-1"])

    {:ok, manifest} =
      Protocol.sign_admin(
        "manifest",
        %{
          "id" => "series:1",
          "series_id" => "series",
          "round" => 1,
          "rounds" => 1,
          "phase" => "train",
          "workload" => "campaign_self_play",
          "start_seed" => 100,
          "chunk_size" => 1,
          "chunk_count" => 2,
          "engine_version" => "eng-1",
          "model_revision" => String.duplicate("a", 64),
          "simulations" => 1,
          "ascension" => 0,
          "width" => 16,
          "heads" => 2,
          "layers" => 1,
          "learning_rate" => 0.001,
          "eval_runs" => 0,
          "character" => "all",
          "strategic_replay_rounds" => 1,
          "tactical_replay_rounds" => 3
        },
        "main",
        priv,
        1_000
      )

    assert %{"ok" => true, "outcome" => "applied"} =
             GenServer.call(ctrl, ["apply_message", manifest, 1_000])

    inv = GenServer.call(ctrl, ["inventory"])
    assert Map.has_key?(inv["manifests"], "series:1")

    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "slot completions feed mesh rates and mesh presence publication has no payload" do
    {:ok, replica} = Replica.start_link(name: nil)
    test_pid = self()
    mesh_start_fun = fn _opts -> MeshProbe.start_link(test_pid) end
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica, mesh_start_fun: mesh_start_fun)

    config = %{
      "mesh_id" => "mesh-rates",
      "peer_id" => "local",
      "url" => "ws://localhost/room",
      "hello" => %{
        "peer_id" => "local",
        "runtime" => "popcorn",
        "workers" => 2,
        "engine_version" => "e"
      }
    }

    assert %{"ok" => true} = GenServer.call(ctrl, ["mesh_open", config])
    assert %{"ok" => true} = GenServer.call(ctrl, ["scheduler_start", "local", "e", 2])

    assert %{"ok" => true, "broadcasted" => false} =
             GenServer.call(ctrl, [
               "scheduler_slot_complete",
               1,
               "missing",
               0,
               "digest",
               %{"count" => 12}
             ])

    assert_receive {:mesh_cast, {:record_completion, 1, 12}}

    assert %{"ok" => true} =
             GenServer.call(ctrl, ["scheduler_slot_complete", 1, "missing", 0, "digest", %{}])

    refute_receive {:mesh_cast, {:record_completion, _, _}}, 50
    :ok = GenServer.cast(ctrl, ["mesh_publish_presence"])
    assert_receive {:mesh_cast, :publish_presence}

    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "control wires mesh ready, disconnect, replacement, and close directly to blob coordination" do
    test_pid = self()

    {:ok, blobs} =
      BlobCoordinator.start_link(
        name: nil,
        request_fun: fn peer, digest -> send(test_pid, {:blob_request, peer, digest}) end,
        stall_timeout_ms: 1_000
      )

    mesh_start_fun = fn opts ->
      send(test_pid, {:mesh_options, opts})
      Agent.start_link(fn -> :mesh end)
    end

    {:ok, ctrl} =
      Control.start_link(name: nil, blob_coordinator: blobs, mesh_start_fun: mesh_start_fun)

    config = %{
      "mesh_id" => "mesh-1",
      "peer_id" => "local",
      "url" => "ws://localhost/room",
      "hello" => %{
        "peer_id" => "local",
        "runtime" => "control_plane",
        "workers" => 0,
        "engine_version" => "engine"
      }
    }

    assert %{"ok" => true} = GenServer.call(ctrl, ["mesh_open", config])
    assert_receive {:mesh_options, opts}
    on_event = Keyword.fetch!(opts, :on_event)
    on_event.({:mesh_state, %{"ready" => ["peer-a", "peer-b"], "computePeers" => []}})

    digest = String.duplicate("b", 64)
    task = Task.async(fn -> BlobCoordinator.fetch(blobs, digest) end)
    assert_receive {:blob_request, "peer-a", ^digest}

    on_event.({:mesh_peer_closed, "peer-a"})
    assert_receive {:blob_request, "peer-b", ^digest}

    assert %{"ok" => true} =
             GenServer.call(ctrl, ["mesh_open", %{config | "mesh_id" => "mesh-2"}])

    assert_receive {:mesh_options, _replacement_opts}

    next_digest = String.duplicate("c", 64)
    next = Task.async(fn -> BlobCoordinator.fetch(blobs, next_digest, start_timeout_ms: 20) end)
    assert {:error, :timeout} = Task.await(next, 200)
    refute_receive {:blob_request, _, ^next_digest}
    assert %{"ok" => true} = GenServer.call(ctrl, ["mesh_close", "mesh-2"])

    BlobCoordinator.complete(blobs, digest)
    assert :ok = Task.await(task, 200)
    GenServer.stop(ctrl)
    GenServer.stop(blobs)
  end

  test "control bridges protocol preparation, verification, and ID formatting" do
    {:ok, ctrl} = Control.start_link(name: nil)
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    public_hex = Base.encode16(pub, case: :lower)
    body = %{"manifest_id" => "series:1", "status" => "paused", "revision" => 1}

    assert %{"ok" => true, "message" => message, "payload" => payload} =
             GenServer.call(ctrl, ["prepare_admin", "lifecycle", body, "main", 123])

    assert payload == Protocol.canonical_payload(message)

    {:ok, signed} = Protocol.sign_admin("lifecycle", body, "main", priv, 123)
    assert %{"ok" => true} = GenServer.call(ctrl, ["verify_admin", signed, "main", public_hex])
    assert GenServer.call(ctrl, ["format_id", "round", "series", 2]) == "series:2"
    assert GenServer.call(ctrl, ["format_id", "eval", "series", 2]) == "series:2:eval"

    assert GenServer.call(ctrl, ["format_id", "final_eval", "series", "candidate"]) ==
             "series:final:candidate"

    GenServer.stop(ctrl)
  end

  test "control validates CLI config through Launch and formats the proposal id" do
    {:ok, ctrl} = Control.start_link(name: nil)
    raw = %{"launchMode" => "fresh", "initSeed" => 7}

    assert %{
             "ok" => true,
             "normalizedConfig" => normalized,
             "manifestConfig" => manifest,
             "manifestId" => "series:1"
           } =
             GenServer.call(ctrl, ["validate_launch_config", raw, "series"])

    assert normalized["initSeed"] == 7
    assert manifest["init_seed"] == 7

    assert %{
             "ok" => false,
             "error" => "INVALID_LAUNCH_CONFIG",
             "details" => %{"issues" => [_ | _]}
           } =
             GenServer.call(ctrl, ["validate_launch_config", %{"bad" => true}])

    GenServer.stop(ctrl)
  end

  test "control validates launch seed coverage through the live replica" do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica)

    config = %{
      "launch_mode" => "fresh",
      "init_seed" => 0,
      "start_seed" => 100,
      "chunk_count" => 10,
      "rounds" => 2,
      "round" => 1,
      "eval_runs" => 4,
      "eval_start_seed" => 1_000,
      "width" => 16,
      "heads" => 2
    }

    assert GenServer.call(ctrl, ["held_out_seed_coverage", config]).status == "disjoint"
    assert %{"ok" => true} = GenServer.call(ctrl, ["validate_launch", config])
    assert %{} = GenServer.call(ctrl, ["series_held_out_coverage"])

    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "control resolves launch proposals against replica checkpoints" do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica)

    config = %{
      "launchMode" => "fresh",
      "initSeed" => 3,
      "rounds" => 1,
      "runsPerRound" => 2,
      "evalRuns" => 0
    }

    assert %{"ok" => true, "proposal" => proposal} =
             GenServer.call(ctrl, ["resolve_launch_proposal", %{"config" => config}])

    assert proposal.launchMode == "fresh"

    assert %{"ok" => true, "preview" => preview} =
             GenServer.call(ctrl, ["preview_launch", %{"config" => config}])

    assert preview["valid"]

    assert %{"ok" => false, "error" => %{"code" => "INVALID_LAUNCH_CONFIG"}} =
             GenServer.call(ctrl, ["resolve_launch_proposal", %{"config" => %{"bad" => true}}])

    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "control rejects extension of a series without completed training" do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica)

    assert %{"ok" => false, "error" => %{"code" => "SERIES_INCOMPLETE"}} =
             GenServer.call(ctrl, ["prepare_extension", "missing", 1, nil, %{}])

    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "control bridges final panel inspection, reservation, and reconciliation" do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica)

    panel = %{
      "start_seed" => 2_000_000,
      "eval_runs" => 4,
      "simulations" => 4,
      "character" => "all",
      "ascension" => 0
    }

    inspected = GenServer.call(ctrl, ["inspect_final_panel", "missing", %{"panel" => panel}])
    assert inspected["checkpoints"] == []
    assert inspected["suggestedStartSeed"] == 2_000_000
    assert inspected["coverage"].status == "unknown"

    assert %{"ok" => false, "error" => "SERIES_INCOMPLETE"} =
             GenServer.call(ctrl, ["validate_final_panel_reservation", "missing", panel])

    assert %{status: "idle"} = GenServer.call(ctrl, ["plan_final_reconciliation", %{}, "engine"])
    assert %{} = GenServer.call(ctrl, ["final_panel_conflicts", %{}])
    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "control process emits events through configured Transport" do
    {:ok, pid} = Control.start_link(name: nil)
    :ok = GenServer.cast(pid, {:emit, %{type: "ready"}})
    assert_receive {:transport_event, %{type: "ready"}}
    GenServer.stop(pid)
  end

  test "Transport delegates run_js to configured implementation" do
    assert {:ok, {:ran, "() => 1", %{a: 1}}} = Transport.run_js("() => 1", %{a: 1})
  end

  test "memory_stats returns BEAM memory categories and top processes without mutating state" do
    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: nil, replica: replica)

    stats = GenServer.call(ctrl, ["memory_stats"])
    assert stats["ok"] == true
    assert is_integer(stats["process_count"]) and stats["process_count"] > 0
    assert is_integer(stats["memory"]["total"]) and stats["memory"]["total"] > 0
    assert is_integer(stats["memory"]["processes"])
    assert is_integer(stats["memory"]["binary"])
    assert is_list(stats["top_processes"]) and stats["top_processes"] != []
    assert GenServer.call(ctrl, :status)["manifest_count"] == 0

    GenServer.stop(ctrl)
    GenServer.stop(replica)
  end

  test "mesh update triggers enter OTP and an active target is announced on replacement meshes" do
    test_pid = self()
    {:ok, session} = Session.start_link(name: nil)
    emit = fn event -> send(test_pid, {:engine_update_event, event}) end

    {:ok, update} =
      EngineUpdate.start_link(
        name: nil,
        session: session,
        control: :control_for_engine_update_test,
        emit_fun: emit
      )

    mesh_start_fun = fn opts ->
      send(test_pid, {:mesh_options, opts})
      GenServer.start_link(MeshProbe, test_pid)
    end

    {:ok, replica} = Replica.start_link(name: nil)

    {:ok, ctrl} =
      Control.start_link(
        name: :control_for_engine_update_test,
        replica: replica,
        engine_update: update,
        mesh_start_fun: mesh_start_fun
      )

    Process.unlink(session)
    Process.unlink(update)
    Process.unlink(replica)
    Process.unlink(ctrl)

    config = %{
      "mesh_id" => "engine-update-mesh-1",
      "peer_id" => "local",
      "url" => "ws://localhost/room",
      "hello" => %{
        "peer_id" => "local",
        "runtime" => "control_plane",
        "workers" => 0,
        "engine_version" => @deployed
      }
    }

    EngineUpdate.initialize(update, @current, false)
    assert %{"ok" => true} = GenServer.call(ctrl, ["mesh_open", config])
    assert_receive {:mesh_options, opts}
    on_event = Keyword.fetch!(opts, :on_event)
    on_event.({:mesh_engine_update, @deployed, "peer", false})

    assert_receive {:engine_update_event, %{"event" => "engine_update_fetch", "token" => token}},
                   500

    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:engine_update_event, %{"event" => "engine_update_drain"}}, 500
    assert_receive {:mesh_cast, {:announce_engine_update, @deployed, true}}, 500

    assert %{"ok" => true} =
             GenServer.call(ctrl, ["mesh_open", %{config | "mesh_id" => "engine-update-mesh-2"}])

    assert_receive {:mesh_options, _}
    assert_receive {:mesh_cast, {:announce_engine_update, @deployed, true}}, 500

    GenServer.stop(ctrl)
    GenServer.stop(update)
    GenServer.stop(session)
    GenServer.stop(replica)
  end

  test "an active update drains existing and newly started schedulers" do
    test_pid = self()
    {:ok, session} = Session.start_link(name: nil)
    emit = fn event -> send(test_pid, {:engine_update_event, event}) end
    control_name = :control_for_scheduler_update_test

    {:ok, update} =
      EngineUpdate.start_link(name: nil, session: session, control: control_name, emit_fun: emit)

    {:ok, replica} = Replica.start_link(name: nil)
    {:ok, ctrl} = Control.start_link(name: control_name, replica: replica, engine_update: update)
    Process.unlink(session)
    Process.unlink(update)
    Process.unlink(replica)
    Process.unlink(ctrl)

    target = String.duplicate("b", 64)
    EngineUpdate.initialize(update, String.duplicate("a", 64), false)
    assert %{"ok" => true} = GenServer.call(ctrl, ["scheduler_start", "local", "engine", 1])
    EngineUpdate.notice(update, target)

    assert_receive {:engine_update_event, %{"event" => "engine_update_fetch", "token" => token}},
                   500

    EngineUpdate.fetch_result(update, token, target)
    assert_receive {:engine_update_event, %{"event" => "engine_update_drain"}}, 500
    assert target == EngineUpdate.target_version(update)
    Process.sleep(10)
    state = :sys.get_state(ctrl)
    assert %{draining: true} = Scheduler.status(state.scheduler)

    assert %{"ok" => true} = GenServer.call(ctrl, ["scheduler_start", "local", "engine", 1])
    state = :sys.get_state(ctrl)
    assert %{draining: true} = Scheduler.status(state.scheduler)

    EngineUpdate.initialize(update, String.duplicate("c", 64), false)
    assert is_nil(EngineUpdate.target_version(update))
    assert %{"ok" => true} = GenServer.call(ctrl, ["scheduler_start", "local", "engine", 1])
    state = :sys.get_state(ctrl)
    assert %{draining: false} = Scheduler.status(state.scheduler)

    GenServer.stop(ctrl)
    GenServer.stop(update)
    GenServer.stop(session)
    GenServer.stop(replica)
  end
end
