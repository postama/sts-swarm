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
      {:ok, %{peer_pid: peer_pid, remote_id: remote_id, test_pid: self()}}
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
    def send_data(%{remote_id: remote_id}, json) do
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
end
