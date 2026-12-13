defmodule SpireSwarm.BlobCoordinatorTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.BlobCoordinator

  @digest String.duplicate("a", 64)

  test "a short prefetch deadline leaves a shared interactive download running" do
    test_pid = self()

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        peers_fun: fn -> ["peer-a"] end,
        request_fun: fn peer, digest -> send(test_pid, {:requested, peer, digest}) end,
        stall_timeout_ms: 500,
        transfer_timeout_ms: 500
      )

    prefetch = Task.async(fn -> BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 25) end)

    interactive =
      Task.async(fn -> BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 500) end)

    assert_receive {:requested, "peer-a", @digest}
    # Only one request was sent despite two waiters
    refute_receive {:requested, _, _}, 10

    assert {:error, :timeout} = Task.await(prefetch, 200)
    assert BlobCoordinator.pending_digests(coord) == [@digest]

    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(interactive, 200)
    assert BlobCoordinator.pending_digests(coord) == []
  end

  test "a prefetch that receives a first part upgrades to the normal transfer deadline" do
    test_pid = self()

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        peers_fun: fn -> ["peer-a"] end,
        request_fun: fn peer, digest -> send(test_pid, {:requested, peer, digest}) end,
        stall_timeout_ms: 500,
        transfer_timeout_ms: 500
      )

    prefetch = Task.async(fn -> BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 25) end)
    assert_receive {:requested, "peer-a", @digest}

    BlobCoordinator.part_progress(coord, @digest, "peer-a")
    Process.sleep(45)
    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(prefetch, 200)
  end

  test "rotates to another peer on stall or serving-peer disconnect" do
    test_pid = self()
    {:ok, peers_agent} = Agent.start_link(fn -> ["peer-a", "peer-b"] end)

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        peers_fun: fn -> Agent.get(peers_agent, & &1) end,
        request_fun: fn peer, digest -> send(test_pid, {:requested, peer, digest}) end,
        stall_timeout_ms: 30,
        transfer_timeout_ms: 500
      )

    task = Task.async(fn -> BlobCoordinator.fetch(coord, @digest) end)
    assert_receive {:requested, "peer-a", @digest}

    # Stall triggers rotation to peer-b
    assert_receive {:requested, "peer-b", @digest}, 200

    # Disconnect of peer-b rotates immediately back to peer-a
    Agent.update(peers_agent, fn _ -> ["peer-a"] end)
    BlobCoordinator.peer_disconnected(coord, "peer-b")
    assert_receive {:requested, "peer-a", @digest}, 200

    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(task, 200)
  end
end
