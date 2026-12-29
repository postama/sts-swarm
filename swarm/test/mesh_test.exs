defmodule SpireSwarm.MeshTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Mesh
  alias SpireSwarm.PeerSupervisor
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica

  # In-memory signaling + WebRTC fabric so two full OTP Mesh supervision trees
  # can discover, negotiate, sync, and gossip deterministically in `mix test`.
  defmodule InMemoryFabric do
    use Agent

    def start_link do
      Agent.start_link(fn -> %{sockets: %{}, rtc: %{}, presence_enabled: true} end)
    end

    def register_socket(fabric, mesh_pid, peer_id) do
      Agent.get_and_update(fabric, fn state ->
        others = Map.keys(state.sockets) |> Enum.reject(&(&1 == peer_id))
        next = put_in(state.sockets[peer_id], mesh_pid)
        {others, next}
      end)
    end

    def peer_socket(fabric, peer_id) do
      Agent.get(fabric, &Map.get(&1.sockets, peer_id))
    end

    def all_sockets(fabric) do
      Agent.get(fabric, & &1.sockets)
    end

    def set_presence_enabled(fabric, enabled?) do
      Agent.update(fabric, &%{&1 | presence_enabled: enabled?})
    end

    def presence_enabled?(fabric) do
      Agent.get(fabric, & &1.presence_enabled)
    end

    def unregister_socket(fabric, peer_id) do
      Agent.update(fabric, fn state ->
        %{state | sockets: Map.delete(state.sockets, peer_id)}
      end)
    end

    def register_rtc(fabric, local_id, remote_id, peer_pid) do
      Agent.update(fabric, fn state ->
        put_in(state.rtc[{local_id, remote_id}], peer_pid)
      end)
    end

    def lookup_rtc(fabric, local_id, remote_id) do
      Agent.get(fabric, &Map.get(&1.rtc, {local_id, remote_id}))
    end

    def unregister_rtc(fabric, local_id, remote_id, peer_pid) do
      Agent.update(fabric, fn state ->
        case Map.get(state.rtc, {local_id, remote_id}) do
          ^peer_pid -> %{state | rtc: Map.delete(state.rtc, {local_id, remote_id})}
          _ -> state
        end
      end)
    end
  end

  defmodule TestSignalingDriver do
    @behaviour SpireSwarm.Mesh.SignalingDriver

    @impl true
    def connect(mesh_pid, fabric_key) do
      fabric = :persistent_term.get(fabric_key)
      send(mesh_pid, :ws_open)
      {:ok, %{fabric: fabric, mesh_pid: mesh_pid, peer_id: nil}}
    end

    @impl true
    def send_text(%{fabric: fabric, mesh_pid: mesh_pid}, "ping") do
      _ = fabric
      send(mesh_pid, {:ws_message, "pong"})
      :ok
    end

    def send_text(%{fabric: fabric, mesh_pid: mesh_pid}, text) do
      case JSON.decode!(text) do
        %{"type" => "join", "peer_id" => peer_id} ->
          others = InMemoryFabric.register_socket(fabric, mesh_pid, peer_id)
          send(mesh_pid, {:ws_message, JSON.encode!(%{"type" => "peers", "peers" => others})})

          for other_id <- others do
            if other_pid = InMemoryFabric.peer_socket(fabric, other_id) do
              send(
                other_pid,
                {:ws_message, JSON.encode!(%{"type" => "peer_joined", "peer_id" => peer_id})}
              )
            end
          end

          :ok

        %{"type" => "signal", "to" => to_id, "signal" => signal} ->
          from_id =
            fabric
            |> InMemoryFabric.all_sockets()
            |> Enum.find_value(fn {id, pid} -> if pid == mesh_pid, do: id end)

          if target = InMemoryFabric.peer_socket(fabric, to_id) do
            send(
              target,
              {:ws_message,
               JSON.encode!(%{"type" => "signal", "from" => from_id, "signal" => signal})}
            )
          end

          :ok

        %{"type" => "engine_update"} = message ->
          sockets = InMemoryFabric.all_sockets(fabric)
          from = Enum.find_value(sockets, fn {id, pid} -> if pid == mesh_pid, do: id end)
          wire = JSON.encode!(Map.put(message, "from", from))

          for {_id, pid} <- sockets, pid != mesh_pid do
            send(pid, {:ws_message, wire})
          end

          :ok
      end
    end

    @impl true
    def close(_handle), do: :ok
  end

  defmodule TestPeerDriver do
    @behaviour SpireSwarm.Peer.Driver

    @impl true
    def open(peer_pid, %{local_id: local_id, remote_id: remote_id, ice_servers: [fabric_key]}) do
      fabric = :persistent_term.get(fabric_key)
      InMemoryFabric.register_rtc(fabric, local_id, remote_id, peer_pid)
      {:ok, %{fabric: fabric, local_id: local_id, remote_id: remote_id, peer_pid: peer_pid}}
    end

    @impl true
    def create_offer(%{peer_pid: peer_pid}) do
      send(peer_pid, {:rtc_local_signal, %{"description" => %{"type" => "offer"}}})
      :ok
    end

    @impl true
    def receive_signal(
          %{fabric: fabric, local_id: local_id, remote_id: remote_id, peer_pid: peer_pid},
          %{"description" => %{"type" => "offer"}}
        ) do
      send(peer_pid, {:rtc_local_signal, %{"description" => %{"type" => "answer"}}})
      send(peer_pid, :rtc_open)

      if remote_pid = InMemoryFabric.lookup_rtc(fabric, remote_id, local_id) do
        send(remote_pid, :rtc_open)
      end

      :ok
    end

    def receive_signal(_handle, _signal), do: :ok

    @impl true
    def send_data(%{fabric: fabric, local_id: local_id, remote_id: remote_id}, json) do
      presence? = JSON.decode!(json)["type"] == "presence"

      if remote_pid = InMemoryFabric.lookup_rtc(fabric, remote_id, local_id) do
        if not presence? or InMemoryFabric.presence_enabled?(fabric) do
          send(remote_pid, {:rtc_message, json})
        end
      end

      :ok
    end

    @impl true
    def close(%{fabric: fabric, local_id: local_id, remote_id: remote_id, peer_pid: peer_pid}) do
      InMemoryFabric.unregister_rtc(fabric, local_id, remote_id, peer_pid)
      :ok
    end
  end

  defp make_hello(peer_id, engine_version, workers \\ 0) do
    runtime = if workers == 0, do: "control_plane", else: "popcorn"

    {:ok, msg} =
      Protocol.wire_message("hello", %{
        "peer_id" => peer_id,
        "runtime" => runtime,
        "workers" => workers,
        "engine_version" => engine_version
      })

    msg
  end

  defp sample_manifest(priv, engine_version) do
    {:ok, manifest} =
      Protocol.sign_admin(
        "manifest",
        %{
          "id" => "series:1",
          "series_id" => "series",
          "round" => 1,
          "rounds" => 2,
          "phase" => "train",
          "workload" => "campaign_self_play",
          "start_seed" => 100,
          "chunk_size" => 1,
          "chunk_count" => 4,
          "engine_version" => engine_version,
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

    manifest
  end

  test "two OTP meshes discover, negotiate, anti-entropy sync, and gossip live updates" do
    {:ok, fabric} = InMemoryFabric.start_link()
    fabric_key = {:mesh_test_fabric, make_ref()}
    :persistent_term.put(fabric_key, fabric)
    on_exit(fn -> :persistent_term.erase(fabric_key) end)

    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, authority} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    ev = "engine-v1"
    test = self()

    [replica_a, replica_b] =
      for peer <- ["peer-a", "peer-b"] do
        {:ok, replica} =
          Replica.start_link(
            name: nil,
            authority: authority,
            engine_version: ev,
            emit: &send(test, {peer, &1})
          )

        replica
      end

    {:ok, sup_a} = PeerSupervisor.start_link(name: nil)
    {:ok, sup_b} = PeerSupervisor.start_link(name: nil)
    {:ok, clock} = Agent.start_link(fn -> 100_000 end)

    # Seed peer A with a signed manifest before peer B joins
    manifest = sample_manifest(priv, ev)
    assert {:ok, :applied} = Replica.apply_message(replica_a, manifest)

    {:ok, mesh_a} =
      Mesh.start_link(
        peer_id: "peer-a",
        url: fabric_key,
        hello: make_hello("peer-a", ev, 2),
        replica: replica_a,
        peer_supervisor: sup_a,
        signaling_driver: TestSignalingDriver,
        peer_driver: TestPeerDriver,
        ice_servers: [fabric_key],
        clock_fun: fn -> Agent.get(clock, & &1) end,
        notify_pid: self(),
        presence_interval_ms: 20,
        presence_timeout_ms: 100,
        on_event: fn event -> send(test, {"peer-a", event}) end
      )

    assert_receive {:mesh_joined, "peer-a"}
    Mesh.record_completion(mesh_a, 0, 3)
    Mesh.record_completion(mesh_a, 1, 6)
    Mesh.record_completion(mesh_a, -1, 100)
    Mesh.record_completion(mesh_a, 2, 100)
    Mesh.record_completion(mesh_a, 0, 0)
    Mesh.record_completion(mesh_a, 0, -1)
    Mesh.publish_presence(mesh_a)

    {:ok, mesh_b} =
      Mesh.start_link(
        peer_id: "peer-b",
        url: fabric_key,
        hello: make_hello("peer-b", ev, 0),
        replica: replica_b,
        peer_supervisor: sup_b,
        signaling_driver: TestSignalingDriver,
        peer_driver: TestPeerDriver,
        ice_servers: [fabric_key],
        notify_pid: self(),
        presence_interval_ms: 20,
        presence_timeout_ms: 100,
        on_event: fn event -> send(test, {"peer-b", event}) end
      )

    assert_receive {:mesh_joined, "peer-b"}
    assert_receive {:mesh_peer_ready, "peer-a"}, 1_000
    assert_receive {:mesh_peer_ready, "peer-b"}, 1_000

    assert_receive {"peer-b",
                    %{
                      "source" => "sync",
                      "remote_id" => "peer-a",
                      "changes" => [%{"message" => ^manifest}]
                    }}

    assert Replica.get_manifest(replica_b, "series:1").manifest["id"] == "series:1"
    assert Mesh.snapshot(mesh_a).connected == 1
    assert Mesh.snapshot(mesh_b).connected == 1

    assert_receive {"peer-b",
                    {:mesh_state,
                     %{
                       "ready" => ["peer-a"],
                       "computePeers" => [
                         %{
                           "peerId" => "peer-a",
                           "workers" => 2,
                           "slotSimsPerSec" => [0.05, 0.1]
                         }
                       ]
                     }}},
                   1_000

    # The periodic OTP tick observes new counts without a JS rates callback.
    Mesh.record_completion(mesh_a, 0, 3)

    assert_receive {"peer-b",
                    {:mesh_state,
                     %{
                       "computePeers" => [
                         %{"peerId" => "peer-a", "slotSimsPerSec" => [0.1, 0.1]}
                       ]
                     }}},
                   1_000

    # Presence publication uses the same OTP rolling window and expires entries
    # at the 60-second boundary.
    Agent.update(clock, &(&1 + 60_000))
    Mesh.publish_presence(mesh_a)

    assert_receive {"peer-b",
                    {:mesh_state,
                     %{
                       "ready" => ["peer-a"],
                       "computePeers" => [
                         %{"peerId" => "peer-a", "slotSimsPerSec" => [+0.0, +0.0]}
                       ]
                     }}},
                   1_000

    InMemoryFabric.set_presence_enabled(fabric, false)

    assert_receive {"peer-b", {:mesh_state, %{"ready" => ["peer-a"], "computePeers" => []}}},
                   1_000

    assert Mesh.snapshot(mesh_b).ready_peers == ["peer-a"]

    # Live gossip: Peer B broadcasts a signed lifecycle pause -> Peer A receives & applies it
    {:ok, pause} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => "series:1", "status" => "paused", "revision" => 1},
        "main",
        priv
      )

    assert {:ok, :applied} = Replica.apply_message(replica_b, pause)
    Mesh.broadcast(mesh_b, pause)

    assert_receive {"peer-a", %{"source" => "live", "changes" => [%{"message" => ^pause}]}}, 1_000
    assert Replica.get_manifest(replica_a, "series:1").lifecycle["status"] == "paused"

    Mesh.close(mesh_a)
    Mesh.close(mesh_b)
  end

  test "relays engine updates between peers rejected before replica sync" do
    {:ok, fabric} = InMemoryFabric.start_link()
    fabric_key = {:mesh_test_fabric, make_ref()}
    :persistent_term.put(fabric_key, fabric)
    on_exit(fn -> :persistent_term.erase(fabric_key) end)

    {pub, _priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, authority} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))

    {:ok, replica_a} =
      Replica.start_link(name: nil, authority: authority, engine_version: "eng-A")

    {:ok, replica_b} =
      Replica.start_link(name: nil, authority: authority, engine_version: "eng-B")

    {:ok, sup_a} = PeerSupervisor.start_link(name: nil)
    {:ok, sup_b} = PeerSupervisor.start_link(name: nil)

    {:ok, mesh_a} =
      Mesh.start_link(
        peer_id: "peer-a",
        url: fabric_key,
        hello: make_hello("peer-a", "eng-A"),
        replica: replica_a,
        peer_supervisor: sup_a,
        signaling_driver: TestSignalingDriver,
        peer_driver: TestPeerDriver,
        ice_servers: [fabric_key],
        notify_pid: self()
      )

    assert_receive {:mesh_joined, "peer-a"}, 1_000

    {:ok, mesh_b} =
      Mesh.start_link(
        peer_id: "peer-b",
        url: fabric_key,
        hello: make_hello("peer-b", "eng-B"),
        replica: replica_b,
        peer_supervisor: sup_b,
        signaling_driver: TestSignalingDriver,
        peer_driver: TestPeerDriver,
        ice_servers: [fabric_key],
        notify_pid: self()
      )

    assert_receive {:mesh_engine_mismatch, "peer-b"}, 1_000
    assert Mesh.snapshot(mesh_a).engine_mismatch == true
    assert Mesh.snapshot(mesh_a).connected == 0
    assert Mesh.snapshot(mesh_a).sync == %{requests: 0, sent_manifests: 0, sent_results: 0}
    assert Mesh.snapshot(mesh_b).sync == %{requests: 0, sent_manifests: 0, sent_results: 0}

    Mesh.announce_engine_update(mesh_a, "eng-B")
    assert_receive {:mesh_engine_update, "eng-B", "peer-a", true}, 1_000
    assert Mesh.snapshot(mesh_b).updating_peers == %{"peer-a" => "eng-B"}

    send(mesh_b, {:ws_message, JSON.encode!(%{"type" => "peer_left", "peer_id" => "peer-a"})})
    assert Mesh.snapshot(mesh_b).updating_peers == %{}

    Mesh.close(mesh_a)
    Mesh.close(mesh_b)
  end

  test "re-announces the update after signaling reconnect and flushes ready peers" do
    {:ok, fabric} = InMemoryFabric.start_link()
    fabric_key = {:mesh_test_fabric, make_ref()}
    :persistent_term.put(fabric_key, fabric)
    on_exit(fn -> :persistent_term.erase(fabric_key) end)

    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, authority} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))

    test = self()

    [{mesh_a, replica_a}, {mesh_b, replica_b}] =
      for peer_id <- ["peer-a", "peer-b"] do
        {:ok, replica} =
          Replica.start_link(
            name: nil,
            authority: authority,
            engine_version: "eng-A",
            emit: &send(test, {peer_id, &1})
          )

        {:ok, supervisor} = PeerSupervisor.start_link(name: nil)

        {:ok, mesh} =
          Mesh.start_link(
            peer_id: peer_id,
            url: fabric_key,
            hello: make_hello(peer_id, "eng-A"),
            replica: replica,
            peer_supervisor: supervisor,
            signaling_driver: TestSignalingDriver,
            peer_driver: TestPeerDriver,
            ice_servers: [fabric_key],
            notify_pid: self(),
            reconnect_delay_ms: 10
          )

        assert_receive {:mesh_joined, ^peer_id}, 1_000
        {mesh, replica}
      end

    assert_receive {:mesh_peer_ready, "peer-a"}, 1_000
    assert_receive {:mesh_peer_ready, "peer-b"}, 1_000

    Mesh.announce_engine_update(mesh_a, "eng-B")
    assert_receive {:mesh_engine_update, "eng-B", "peer-a", true}, 1_000
    assert Mesh.snapshot(mesh_b).updating_peers == %{"peer-a" => "eng-B"}

    InMemoryFabric.unregister_socket(fabric, "peer-a")
    send(mesh_b, {:ws_message, JSON.encode!(%{"type" => "peer_left", "peer_id" => "peer-a"})})
    assert Mesh.snapshot(mesh_b).updating_peers == %{}
    send(mesh_a, :ws_close)

    assert_receive {:mesh_reconnected, "peer-a"}, 1_000
    assert_receive {:mesh_engine_update, "eng-B", "peer-a", true}, 1_000
    assert Mesh.snapshot(mesh_b).updating_peers == %{"peer-a" => "eng-B"}
    assert Mesh.snapshot(mesh_a).ready_peers == ["peer-b"]

    manifest = sample_manifest(priv, "eng-A")
    assert {:ok, :applied} = Replica.apply_message(replica_a, manifest)
    Mesh.broadcast(mesh_a, manifest)
    assert :ok = Mesh.flush(mesh_a)

    assert_receive {"peer-b", %{"source" => "live", "changes" => [%{"message" => ^manifest}]}},
                   1_000

    assert Replica.get_manifest(replica_b, "series:1").manifest == manifest

    Mesh.close(mesh_a)
    Mesh.close(mesh_b)
  end
end
