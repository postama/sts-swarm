defmodule SpireSwarm.PeerTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Peer
  alias SpireSwarm.PeerSupervisor
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica

  defmodule FakeDriver do
    @behaviour SpireSwarm.Peer.Driver

    @impl true
    def open(peer_pid, %{remote_id: remote_id}) do
      {:ok, %{peer_pid: peer_pid, remote_id: remote_id}}
    end

    @impl true
    def create_offer(%{peer_pid: peer_pid}) do
      send(peer_pid, {:rtc_local_signal, %{"description" => %{"type" => "offer"}}})
      :ok
    end

    @impl true
    def receive_signal(%{peer_pid: peer_pid}, %{"description" => %{"type" => "offer"}}) do
      send(peer_pid, {:rtc_local_signal, %{"description" => %{"type" => "answer"}}})
      :ok
    end

    def receive_signal(_handle, _signal), do: :ok

    @impl true
    def send_data(%{remote_id: remote_id} = handle, json) do
      if target = Map.get(handle, :test_pid), do: send(target, {:wire, json})

      if target = Process.get({:wire_target, remote_id}) do
        send(target, {:rtc_message, json})
      end

      :ok
    end

    @impl true
    def close(_handle), do: :ok
  end

  defp hello(peer_id, engine_version \\ "eng-1") do
    {:ok, msg} =
      Protocol.wire_message("hello", %{
        "peer_id" => peer_id,
        "runtime" => "control_plane",
        "workers" => 0,
        "engine_version" => engine_version
      })

    msg
  end

  defp start_replica do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    {replica, auth, priv}
  end

  test "rejects mismatched engine_version hello and terminates cleanly" do
    {:ok, sup} = PeerSupervisor.start_link(name: nil)
    {replica, _auth, _priv} = start_replica()

    {:ok, peer} =
      PeerSupervisor.start_peer(sup,
        mesh_pid: self(),
        replica: replica,
        local_id: "peer-a",
        remote_id: "peer-b",
        hello: hello("peer-a", "eng-1"),
        initiate: true,
        driver: FakeDriver
      )

    ref = Process.monitor(peer)
    assert_receive {:peer_signal, "peer-b", %{"description" => %{"type" => "offer"}}}

    send(peer, :rtc_open)
    assert_receive {:peer_open, "peer-b"}

    {:ok, wrong_json} = Protocol.encode(hello("peer-b", "eng-OTHER"))
    send(peer, {:rtc_message, wrong_json})

    assert_receive {:peer_engine_mismatch, "peer-b"}
    assert_receive {:DOWN, ^ref, :process, ^peer, :normal}
  end

  test "glare tie-breaking keeps lower peer offer and drops higher peer offer" do
    {:ok, sup} = PeerSupervisor.start_link(name: nil)
    {replica, _auth, _priv} = start_replica()

    {:ok, lower} =
      PeerSupervisor.start_peer(sup,
        mesh_pid: self(),
        replica: replica,
        local_id: "peer-a",
        remote_id: "peer-b",
        hello: hello("peer-a"),
        initiate: true,
        driver: FakeDriver
      )

    {:ok, higher} =
      PeerSupervisor.start_peer(sup,
        mesh_pid: self(),
        replica: replica,
        local_id: "peer-b",
        remote_id: "peer-a",
        hello: hello("peer-b"),
        initiate: true,
        driver: FakeDriver
      )

    higher_ref = Process.monitor(higher)
    offer = %{"description" => %{"type" => "offer"}}

    # Lower peer ignores incoming offer and stays alive
    Peer.signal(lower, offer)
    assert %{phase: :negotiating} = Peer.status(lower)

    # Higher peer notifies mesh to drop and restart as responder, then exits
    Peer.signal(higher, offer)
    assert_receive {:peer_glare_drop, "peer-a", ^offer}
    assert_receive {:DOWN, ^higher_ref, :process, ^higher, :normal}
  end

  test "negotiation timeout terminates stalled peer" do
    {:ok, sup} = PeerSupervisor.start_link(name: nil)
    {replica, _auth, _priv} = start_replica()

    {:ok, peer} =
      PeerSupervisor.start_peer(sup,
        mesh_pid: self(),
        replica: replica,
        local_id: "peer-a",
        remote_id: "peer-b",
        hello: hello("peer-a"),
        initiate: true,
        driver: FakeDriver,
        negotiation_timeout_ms: 25
      )

    ref = Process.monitor(peer)
    assert_receive {:DOWN, ^ref, :process, ^peer, :normal}, 500
    assert_receive {:peer_closed, "peer-b", ^peer}
  end

  test "outgoing messages are ignored before sync delta and delivered after sync_done with live leases" do
    {peer, replica, priv} = ready_peer_for_sync()

    early = %{"type" => "presence", "peer_id" => "peer-a", "slot_sims_per_sec_milli" => []}
    Peer.send_message(peer, early)
    refute_receive {:wire, _}, 20

    {:ok, sync} = Protocol.wire_message("sync", %{"manifests" => %{}})
    send_wire_message(peer, sync)
    assert_receive {:wire, sync_done_json}
    assert {:ok, %{"type" => "sync_done"}} = JSON.decode(sync_done_json)
    assert_receive {:wire, presence_json}
    assert {:ok, %{"type" => "presence"}} = JSON.decode(presence_json)

    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => "manifest-a",
        "chunk_index" => 0,
        "peer_id" => "peer-a",
        "ttl_ms" => Protocol.max_lease_ms()
      })

    expires_at = System.system_time(:millisecond) + 2_000
    Peer.send_message(peer, claim, expires_at)
    assert_receive {:wire, claim_json}
    assert {:ok, %{"type" => "claim", "ttl_ms" => ttl}} = JSON.decode(claim_json)
    assert ttl in 1..2_000

    expired_claim = %{claim | "manifest_id" => "manifest-expired"}
    Peer.send_message(peer, expired_claim, System.system_time(:millisecond) - 1)

    {:ok, batch} =
      Protocol.sign_admin(
        "gradient_batch",
        %{
          "id" => String.duplicate("a", 64),
          "parent_id" => "manifest-a",
          "parent_revision" => 1,
          "input_digest" => String.duplicate("b", 64),
          "ttl_ms" => Protocol.gradient_batch_ms()
        },
        "main",
        priv
      )

    Peer.send_message(peer, batch, System.system_time(:millisecond) - 1)
    refute_receive {:wire, _}, 20
    assert Process.alive?(peer)
    assert Process.alive?(replica)
  end

  test "rejects blob frames that reach the OTP rtc message path" do
    {peer, _replica, _priv} = ready_peer_for_sync()
    digest = String.duplicate("a", 64)

    for body <- [
          %{"type" => "blob_request", "digest" => digest},
          %{
            "type" => "blob_part",
            "digest" => digest,
            "index" => 0,
            "parts" => 1,
            "data" => "YQ=="
          }
        ] do
      json = JSON.encode!(Map.put(body, "protocol_version", 3))
      send(peer, {:rtc_message, json})

      assert_receive {:peer_rejected, "peer-b", :invalid_message}
      refute_receive {:peer_message, "peer-b", _, _}
    end
  end

  defp ready_peer_for_sync do
    {replica, _auth, priv} = start_replica()

    {:ok, peer} =
      Peer.start_link(
        mesh_pid: self(),
        replica: replica,
        local_id: "peer-a",
        remote_id: "peer-b",
        hello: hello("peer-a"),
        driver: FakeDriver
      )

    observer = self()

    :sys.replace_state(peer, fn state ->
      %{state | handle: Map.put(state.handle, :test_pid, observer)}
    end)

    send(peer, :rtc_open)
    assert_receive {:wire, hello_json}
    assert {:ok, %{"type" => "hello"}} = JSON.decode(hello_json)

    send_wire_message(peer, hello("peer-b"))
    assert_receive {:wire, inventory_json}
    assert {:ok, %{"type" => "sync"}} = JSON.decode(inventory_json)
    {peer, replica, priv}
  end

  defp send_wire_message(peer, message) do
    {:ok, json} = Protocol.encode(message)
    send(peer, {:rtc_message, json})
  end
end
