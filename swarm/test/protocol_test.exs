defmodule SpireSwarm.ProtocolTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Protocol

  @manifest %{
    "type" => "manifest",
    "protocol_version" => 1,
    "id" => "rollouts",
    "workload" => "combat",
    "start_seed" => 101,
    "chunk_size" => 64,
    "chunk_count" => 32,
    "engine_version" => "engine-1"
  }
  @hello %{
    "type" => "hello",
    "protocol_version" => 1,
    "peer_id" => "browser-a",
    "runtime" => "popcorn",
    "workers" => 2,
    "engine_version" => "engine-1"
  }
  @claim %{
    "type" => "claim",
    "protocol_version" => 1,
    "manifest_id" => "rollouts",
    "chunk_index" => 0,
    "peer_id" => "browser-a",
    "lease_ms" => 200
  }
  @result %{
    "type" => "result",
    "protocol_version" => 1,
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

  test "all four messages round-trip as versioned JSON" do
    for message <- [@hello, @manifest, @claim, @result] do
      assert {:ok, json} = Protocol.encode(message)
      assert JSON.decode!(json) == message
      assert Protocol.decode(json) == {:ok, message}
    end

    assert Protocol.decode("{") == {:error, :invalid_json}
    assert Protocol.encode(Map.delete(@claim, "lease_ms")) == {:error, :invalid_message}

    assert Protocol.encode(%{@claim | "chunk_index" => 9_007_199_254_740_992}) ==
             {:error, :invalid_message}
  end

  test "rejects incompatible wire versions" do
    message = %{@hello | "protocol_version" => 2}
    assert Protocol.encode(message) == {:error, :version_mismatch}
    assert Protocol.decode(JSON.encode!(message)) == {:error, :version_mismatch}
  end

  test "accepts a result once and rejects a conflicting digest" do
    assert {:ok, state} = Protocol.new(@manifest)
    assert {:ok, :accepted, state} = Protocol.accept_result(state, @result)

    replay = %{@result | "peer_id" => "browser-b", "summary" => %{@result["summary"] | "hp" => 0}}
    assert Protocol.accept_result(state, replay) == {:ok, :duplicate, state}
    assert state.results == %{0 => @result}

    conflict = %{@result | "digest" => String.duplicate("b", 64)}
    assert Protocol.accept_result(state, conflict) == {:error, :digest_conflict}

    assert Protocol.accept_result(state, %{@result | "chunk_index" => 32}) ==
             {:error, :invalid_chunk}

    assert Protocol.accept_result(state, %{@result | "manifest_id" => "other"}) ==
             {:error, :wrong_manifest}
  end

  test "leases are reclaimable at expiry, and a late result can complete the chunk" do
    assert {:ok, state} = Protocol.new(@manifest)
    assert {:ok, state} = Protocol.claim(state, @claim, -1000)
    next_claim = %{@claim | "peer_id" => "browser-b"}
    assert Protocol.claim(state, next_claim, -801) == {:error, :leased}
    assert {:ok, state} = Protocol.claim(state, next_claim, -800)
    assert {:ok, :accepted, state} = Protocol.accept_result(state, @result)
    assert state.leases == %{}
    assert Protocol.claim(state, next_claim, 0) == {:error, :completed}
  end
end
