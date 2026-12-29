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

  test "peer updates preserve order and a disconnected peer is removed before rotation" do
    test_pid = self()

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        request_fun: fn peer, digest -> send(test_pid, {:requested, peer, digest}) end,
        stall_timeout_ms: 500
      )

    BlobCoordinator.update_peers(coord, ["peer-a", "peer-b"])
    task = Task.async(fn -> BlobCoordinator.fetch(coord, @digest) end)
    assert_receive {:requested, "peer-a", @digest}

    BlobCoordinator.peer_disconnected(coord, "peer-a")
    assert_receive {:requested, "peer-b", @digest}

    BlobCoordinator.peer_disconnected(coord, "peer-b")
    refute_receive {:requested, "peer-b", @digest}, 20

    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(task, 200)
  end

  test "peer replacement clears removed assignments and rotates immediately" do
    test_pid = self()

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        request_fun: fn peer, digest -> send(test_pid, {:requested, peer, digest}) end,
        stall_timeout_ms: 5_000
      )

    BlobCoordinator.update_peers(coord, ["old"])
    task = Task.async(fn -> BlobCoordinator.fetch(coord, @digest) end)
    assert_receive {:requested, "old", @digest}

    BlobCoordinator.update_peers(coord, [])
    assert %{peer_id: nil} = :sys.get_state(coord).pending[@digest]

    BlobCoordinator.update_peers(coord, ["new"])
    assert_receive {:requested, "new", @digest}, 200

    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(task, 200)
  end

  test "sole holder last behind silent peers is reached on subsequent retries after waiter timeout" do
    test_pid = self()
    peers = for i <- 1..12, do: "peer-#{String.pad_leading(Integer.to_string(i), 2, "0")}"
    holder = List.last(peers)

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        peers_fun: fn -> peers end,
        request_fun: fn peer, digest ->
          send(test_pid, {:requested, peer, digest})

          if peer == holder do
            send(test_pid, {:holder_hit, digest})
          end
        end,
        stall_timeout_ms: 15,
        transfer_timeout_ms: 500
      )

    # First attempt times out after probing only a prefix (~7-8 of 12 peers).
    assert {:error, :timeout} =
             BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 110)

    # Second attempt with the same start_timeout_ms (< 12 * stall_timeout_ms)
    # must continue past the silent prefix and reach peer-12.
    retry =
      Task.async(fn ->
        BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 110)
      end)

    assert_receive {:holder_hit, @digest}, 150
    BlobCoordinator.part_progress(coord, @digest, holder)
    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(retry, 200)
    assert BlobCoordinator.pending_digests(coord) == []
  end

  test "cursor wraps around when holder changes and evicts oldest cursors when bounded" do
    test_pid = self()
    peers = ["peer-1", "peer-2", "peer-3"]
    {:ok, holder_agent} = Agent.start_link(fn -> nil end)

    {:ok, coord} =
      BlobCoordinator.start_link(
        name: nil,
        peers_fun: fn -> peers end,
        request_fun: fn peer, digest ->
          send(test_pid, {:requested, peer, digest})

          if Agent.get(holder_agent, & &1) == peer do
            send(test_pid, {:holder_hit, peer, digest})
          end
        end,
        stall_timeout_ms: 15,
        transfer_timeout_ms: 500,
        max_cursors: 2
      )

    # First attempt probes peer-1 and peer-2, times out before peer-3.
    assert {:error, :timeout} = BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 25)
    # Now peer-1 becomes the holder (already in tried set).
    Agent.update(holder_agent, fn _ -> "peer-1" end)

    # Retry probes peer-3 first, then wraps around to peer-1.
    retry = Task.async(fn -> BlobCoordinator.fetch(coord, @digest, start_timeout_ms: 100) end)
    assert_receive {:requested, "peer-3", @digest}, 100
    assert_receive {:holder_hit, "peer-1", @digest}, 100
    BlobCoordinator.part_progress(coord, @digest, "peer-1")
    BlobCoordinator.complete(coord, @digest)
    assert :ok = Task.await(retry, 200)

    # Verify max_cursors bounds saved state across distinct digests.
    Agent.update(holder_agent, fn _ -> nil end)
    d1 = String.duplicate("1", 64)
    d2 = String.duplicate("2", 64)
    d3 = String.duplicate("3", 64)
    assert {:error, :timeout} = BlobCoordinator.fetch(coord, d1, start_timeout_ms: 10)
    assert {:error, :timeout} = BlobCoordinator.fetch(coord, d2, start_timeout_ms: 10)
    assert {:error, :timeout} = BlobCoordinator.fetch(coord, d3, start_timeout_ms: 10)
    state = :sys.get_state(coord)
    assert map_size(state.cursors) == 2
    refute Map.has_key?(state.cursors, d1)
    assert Map.has_key?(state.cursors, d2)
    assert Map.has_key?(state.cursors, d3)
  end
end
