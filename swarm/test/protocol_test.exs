defmodule SpireSwarm.ProtocolTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Protocol

  @private_key :binary.copy(<<42>>, 32)
  {public_key, _key} = :crypto.generate_key(:eddsa, :ed25519, @private_key)
  @authority {"test-room", public_key}

  @manifest %{
    "type" => "manifest",
    "protocol_version" => 3,
    "id" => "rollouts",
    "workload" => "combat",
    "start_seed" => 101,
    "chunk_size" => 64,
    "chunk_count" => 32,
    "engine_version" => "engine-1"
  }
  @hello %{
    "type" => "hello",
    "protocol_version" => 3,
    "peer_id" => "browser-a",
    "runtime" => "popcorn",
    "workers" => 2,
    "engine_version" => "engine-1"
  }
  @claim %{
    "type" => "claim",
    "protocol_version" => 3,
    "manifest_id" => "rollouts",
    "chunk_index" => 0,
    "peer_id" => "browser-a",
    "ttl_ms" => 200
  }
  @result %{
    "type" => "result",
    "protocol_version" => 3,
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
          signed(@manifest),
          @claim,
          @result,
          lifecycle("paused", 1),
          Protocol.inventory(%{}),
          %{"type" => "sync_done", "protocol_version" => 3}
        ] do
      assert {:ok, json} = Protocol.encode(message)
      assert JSON.decode!(json) == message
      assert Protocol.decode(json) == {:ok, message}
    end

    assert Protocol.decode("{") == {:error, :invalid_json}
    assert Protocol.encode(Map.delete(@claim, "ttl_ms")) == {:error, :invalid_message}

    assert Protocol.encode(%{@claim | "chunk_index" => 9_007_199_254_740_992}) ==
             {:error, :invalid_message}
  end

  test "represents control peers without workers and compute presence with per-slot rates" do
    hello = %{@hello | "runtime" => "control_plane", "workers" => 0}
    assert {:ok, json} = Protocol.encode(hello)
    assert Protocol.decode(json) == {:ok, hello}
    assert Protocol.validate(%{hello | "engine_version" => nil}) == {:error, :invalid_message}
    assert Protocol.validate(%{hello | "workers" => 1}) == {:error, :invalid_message}
    assert Protocol.validate(%{@hello | "workers" => 0}) == {:error, :invalid_message}
    assert Protocol.validate(%{@hello | "workers" => 65}) == {:error, :invalid_message}

    presence = %{
      "protocol_version" => Protocol.version(),
      "type" => "presence",
      "peer_id" => "browser-a",
      "slot_sims_per_sec_milli" => [0, 23_501]
    }

    assert {:ok, json} = Protocol.encode(presence)
    assert Protocol.decode(json) == {:ok, presence}

    assert Protocol.validate(%{presence | "slot_sims_per_sec_milli" => [-1]}) ==
             {:error, :invalid_message}
  end

  test "rejects incompatible wire versions" do
    message = %{@hello | "protocol_version" => 1}
    assert Protocol.encode(message) == {:error, :version_mismatch}
    assert Protocol.decode(JSON.encode!(message)) == {:error, :version_mismatch}
  end

  test "accepts a result once and rejects a conflicting digest" do
    assert {:ok, state} = Protocol.new(signed(@manifest), @authority)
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
    assert {:ok, state} = Protocol.new(signed(@manifest), @authority)
    assert {:ok, state} = Protocol.claim(state, @claim, 1000)
    next_claim = %{@claim | "peer_id" => "browser-b"}
    assert state.leases[0]["expires_at"] == 1200
    assert Protocol.claim(state, %{next_claim | "ttl_ms" => 1}, 1199) == {:error, :leased}
    assert {:ok, state} = Protocol.claim(state, next_claim, 1200)
    assert state.leases[0]["expires_at"] == 1400

    assert {:ok, skewed} = Protocol.new(signed(@manifest), @authority)
    assert {:ok, skewed} = Protocol.claim(skewed, @claim, 1_000_000)
    assert skewed.leases[0]["expires_at"] == 1_000_200

    for ttl <- [0, 15_001, 1.5] do
      assert Protocol.claim(state, %{@claim | "ttl_ms" => ttl}, 1200) ==
               {:error, :invalid_message}
    end

    assert {:ok, :accepted, state} = Protocol.accept_result(state, @result)
    assert state.leases == %{}
    assert Protocol.claim(state, next_claim, 0) == {:error, :completed}
  end

  test "merge is commutative, associative and idempotent across manifests and signed lifecycle revisions" do
    a = replica(0, "paused", 2)
    b = replica(8, "active", 3)
    c = replica(31, "canceled", 4)
    {:ok, other} = Protocol.new(signed(%{@manifest | "id" => "other"}), @authority)
    c = Map.put(c, "other", other)

    assert join(a, b) == join(b, a)
    assert join(join(a, b), c) == join(a, join(b, c))
    merged = join(join(a, b), c)
    assert join(merged, merged) == merged
    assert %{status: "canceled", revision: 4, results: results} = merged["rollouts"]
    assert Enum.sort(Map.keys(results)) == [0, 8, 31]
    assert merged["other"] == other
  end

  test "conflicting chunk digests and manifests are rejected during merge" do
    a = replica(0, "active", 0)
    conflicting = put_in(a["rollouts"].results[0]["digest"], String.duplicate("b", 64))
    assert Protocol.merge(a, conflicting, @authority) == {:error, :digest_conflict}
    assert Protocol.merge(conflicting, a, @authority) == {:error, :digest_conflict}

    assert Protocol.merge(
             a,
             put_in(a["rollouts"].manifest, signed(%{@manifest | "start_seed" => 102})),
             @authority
           ) ==
             {:error, :manifest_conflict}
  end

  test "anti-entropy sends only unknown manifests, newer lifecycle, and missing chunks" do
    a = replica(0, "active", 0)
    b = join(a, replica(31, "paused", 1))
    assert Protocol.inventory(b)["manifests"]["rollouts"]["completed"] == "01000080"
    manifest = signed(@manifest)
    assert {:ok, [^manifest, status, first, last]} = Protocol.delta(b, Protocol.inventory(%{}))
    assert status == lifecycle("paused", 1)
    assert [first["chunk_index"], last["chunk_index"]] == [0, 31]
    assert {:ok, [^status, ^last]} = Protocol.delta(b, Protocol.inventory(a))
    assert {:ok, []} = Protocol.delta(b, Protocol.inventory(b))

    {:ok, leased} = Protocol.claim(a["rollouts"], %{@claim | "chunk_index" => 1}, 1000)
    assert join(b, %{"rollouts" => leased}) == b
  end

  test "only the pinned key can publish and advance admin commands in the pinned room" do
    manifest = signed(@manifest)
    assert Protocol.new(@manifest, @authority) == {:error, :invalid_admin_signature}

    assert Protocol.new(%{manifest | "start_seed" => 777}, @authority) ==
             {:error, :invalid_admin_signature}

    assert Protocol.new(manifest, {"another-room", elem(@authority, 1)}) ==
             {:error, :invalid_admin_signature}

    {_other_public, other_private} = :crypto.generate_key(:eddsa, :ed25519)
    assert {:ok, wrong} = Protocol.sign(@manifest, elem(@authority, 0), other_private)
    assert Protocol.new(wrong, @authority) == {:error, :invalid_admin_signature}
    assert {:ok, state} = Protocol.new(manifest, @authority)
    pause = lifecycle("paused", 1)

    assert Protocol.update_lifecycle(state, Map.delete(pause, "signature")) ==
             {:error, :invalid_admin_signature}

    assert Protocol.update_lifecycle(state, %{pause | "status" => "canceled"}) ==
             {:error, :invalid_admin_signature}

    assert {:ok, wrong} = Protocol.sign(pause, elem(@authority, 0), other_private)
    assert Protocol.update_lifecycle(state, wrong) == {:error, :invalid_admin_signature}

    assert {:ok, paused} = Protocol.update_lifecycle(state, pause)
    assert Protocol.claim(paused, @claim, 1000) == {:error, :inactive}
    assert {:ok, resumed} = Protocol.update_lifecycle(paused, lifecycle("active", 2))
    assert {:ok, _} = Protocol.claim(resumed, @claim, 1000)
    assert Protocol.update_lifecycle(resumed, pause) == {:error, :stale_revision}

    assert Protocol.update_lifecycle(resumed, lifecycle("canceled", 2)) ==
             {:error, :stale_revision}

    assert {:ok, canceled} = Protocol.update_lifecycle(resumed, lifecycle("canceled", 3))
    assert canceled.status == "canceled"
    assert Protocol.claim(canceled, @claim, 1000) == {:error, :inactive}
  end

  test "OTP and Node Web Crypto verify each other's canonical admin messages" do
    {room, public_key} = @authority

    input =
      JSON.encode!(%{
        "room" => room,
        "publicKey" => Base.encode16(public_key, case: :lower),
        "messages" => [
          signed(@manifest),
          lifecycle("paused", 1),
          lifecycle("active", 2),
          lifecycle("canceled", 3)
        ]
      })

    {json, 0} = System.cmd("node", ["test/admin_interop.mjs", input])
    %{"publicKey" => key, "messages" => messages} = JSON.decode!(json)
    authority = {room, Base.decode16!(key, case: :lower)}

    [manifest, pause, resume, cancel] = messages
    assert {:ok, state} = Protocol.new(manifest, authority)
    assert {:ok, state} = Protocol.update_lifecycle(state, pause)
    assert {:ok, state} = Protocol.update_lifecycle(state, resume)
    assert {:ok, %{status: "canceled", revision: 3}} = Protocol.update_lifecycle(state, cancel)
  end

  defp signed(message) do
    {:ok, signed} = Protocol.sign(message, elem(@authority, 0), @private_key)
    signed
  end

  defp replica(index, status, revision) do
    {:ok, state} = Protocol.new(signed(@manifest), @authority)
    {:ok, :accepted, state} = Protocol.accept_result(state, %{@result | "chunk_index" => index})

    state =
      if revision > 0,
        do: elem(Protocol.update_lifecycle(state, lifecycle(status, revision)), 1),
        else: state

    %{"rollouts" => state}
  end

  defp join(a, b) do
    assert {:ok, merged} = Protocol.merge(a, b, @authority)
    merged
  end

  defp lifecycle(status, revision) do
    %{
      "type" => "lifecycle",
      "protocol_version" => 3,
      "manifest_id" => "rollouts",
      "status" => status,
      "revision" => revision
    }
    |> signed()
  end
end
