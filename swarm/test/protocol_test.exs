defmodule SpireSwarm.ProtocolTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Protocol

  @manifest %{
    "type" => "manifest",
    "protocol_version" => 2,
    "id" => "rollouts",
    "workload" => "combat",
    "start_seed" => 101,
    "chunk_size" => 64,
    "chunk_count" => 32,
    "engine_version" => "engine-1"
  }
  @hello %{
    "type" => "hello",
    "protocol_version" => 2,
    "peer_id" => "browser-a",
    "runtime" => "popcorn",
    "workers" => 2,
    "engine_version" => "engine-1"
  }
  @claim %{
    "type" => "claim",
    "protocol_version" => 2,
    "manifest_id" => "rollouts",
    "chunk_index" => 0,
    "peer_id" => "browser-a",
    "expires_at" => 1200
  }
  @result %{
    "type" => "result",
    "protocol_version" => 2,
    "manifest_id" => "rollouts",
    "chunk_index" => 0,
    "peer_id" => "browser-a",
    "digest" => String.duplicate("a", 64),
    "summary" => %{
      "count" => 64,
      "wins" => 60,
      "losses" => 4,
      "truncated" => 0,
      "hp" => 100,
      "decisions" => 900,
      "act_ii" => 0,
      "act_iii" => 0
    }
  }

  test "all message types round-trip as versioned JSON" do
    for message <- [
          @hello,
          @manifest,
          @claim,
          @result,
          lifecycle("paused", 1),
          Protocol.inventory(%{}),
          %{"type" => "sync_done", "protocol_version" => 2}
        ] do
      assert {:ok, json} = Protocol.encode(message)
      assert JSON.decode!(json) == message
      assert Protocol.decode(json) == {:ok, message}
    end

    assert Protocol.decode("{") == {:error, :invalid_json}
    assert Protocol.encode(Map.delete(@claim, "expires_at")) == {:error, :invalid_message}

    assert Protocol.encode(%{@claim | "chunk_index" => 9_007_199_254_740_992}) ==
             {:error, :invalid_message}
  end

  test "rejects incompatible wire versions" do
    message = %{@hello | "protocol_version" => 1}
    assert Protocol.encode(message) == {:error, :version_mismatch}
    assert Protocol.decode(JSON.encode!(message)) == {:error, :version_mismatch}
  end

  test "accepts a result once and rejects a conflicting digest" do
    assert {:ok, state} = Protocol.new(@manifest)
    assert {:ok, :accepted, state} = Protocol.accept_result(state, @result)

    replay = %{@result | "peer_id" => "browser-b"}
    assert Protocol.accept_result(state, replay) == {:ok, :duplicate, state}
    assert state.results == %{0 => @result}

    assert Protocol.accept_result(state, put_in(@result["summary"]["hp"], 0)) ==
             {:error, :summary_conflict}

    conflict = %{@result | "digest" => String.duplicate("b", 64)}
    assert Protocol.accept_result(state, conflict) == {:error, :digest_conflict}

    assert Protocol.accept_result(state, %{@result | "chunk_index" => 32}) ==
             {:error, :invalid_chunk}

    assert Protocol.accept_result(state, %{@result | "manifest_id" => "other"}) ==
             {:error, :wrong_manifest}
  end

  test "leases are reclaimable at expiry, and a late result can complete the chunk" do
    assert {:ok, state} = Protocol.new(@manifest)
    assert {:ok, state} = Protocol.claim(state, @claim, 1000)
    next_claim = %{@claim | "peer_id" => "browser-b"}
    assert Protocol.claim(state, next_claim, 1199) == {:error, :leased}
    assert Protocol.claim(state, next_claim, 1200) == {:error, :expired}
    assert {:ok, state} = Protocol.claim(state, %{next_claim | "expires_at" => 1400}, 1200)
    assert {:ok, :accepted, state} = Protocol.accept_result(state, @result)
    assert state.leases == %{}
    assert Protocol.claim(state, next_claim, 0) == {:error, :completed}
  end

  test "merge is commutative, associative and idempotent across manifests and lifecycle ties" do
    a = replica(0, "paused", 2)
    b = replica(8, "active", 3)
    c = replica(31, "canceled", 3)
    {:ok, other} = Protocol.new(%{@manifest | "id" => "other"})
    c = Map.put(c, "other", other)

    assert join(a, b) == join(b, a)
    assert join(join(a, b), c) == join(a, join(b, c))
    merged = join(join(a, b), c)
    assert join(merged, merged) == merged
    assert %{status: "canceled", revision: 3, results: results} = merged["rollouts"]
    assert Enum.sort(Map.keys(results)) == [0, 8, 31]
    assert merged["other"] == other
  end

  test "conflicting chunk digests and manifests are rejected during merge" do
    a = replica(0, "active", 0)
    conflicting = put_in(a["rollouts"].results[0]["digest"], String.duplicate("b", 64))
    assert Protocol.merge(a, conflicting) == {:error, :digest_conflict}
    assert Protocol.merge(conflicting, a) == {:error, :digest_conflict}

    assert Protocol.merge(a, put_in(a["rollouts"].manifest["start_seed"], 102)) ==
             {:error, :manifest_conflict}
  end

  test "anti-entropy sends only unknown manifests, newer lifecycle, and missing chunks" do
    a = replica(0, "active", 0)
    b = join(a, replica(31, "paused", 1))
    assert Protocol.inventory(b)["manifests"]["rollouts"]["completed"] == "01000080"
    assert {:ok, [@manifest, status, first, last]} = Protocol.delta(b, Protocol.inventory(%{}))
    assert status == lifecycle("paused", 1)
    assert [first["chunk_index"], last["chunk_index"]] == [0, 31]
    assert {:ok, [^status, ^last]} = Protocol.delta(b, Protocol.inventory(a))
    assert {:ok, []} = Protocol.delta(b, Protocol.inventory(b))

    {:ok, leased} = Protocol.claim(a["rollouts"], %{@claim | "chunk_index" => 1}, 1000)
    assert join(b, %{"rollouts" => leased}) == b
  end

  defp replica(index, status, revision) do
    {:ok, state} = Protocol.new(@manifest)
    {:ok, :accepted, state} = Protocol.accept_result(state, %{@result | "chunk_index" => index})
    {:ok, state} = Protocol.update_lifecycle(state, lifecycle(status, revision))
    %{"rollouts" => state}
  end

  defp join(a, b) do
    assert {:ok, merged} = Protocol.merge(a, b)
    merged
  end

  defp lifecycle(status, revision) do
    %{
      "type" => "lifecycle",
      "protocol_version" => 2,
      "manifest_id" => "rollouts",
      "status" => status,
      "revision" => revision
    }
  end
end
