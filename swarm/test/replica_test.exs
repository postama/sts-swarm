defmodule SpireSwarm.ReplicaTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica

  @room "experiments"
  @engine_version "test-engine"
  @revision String.duplicate("a", 64)

  defp setup_replica(opts \\ []) do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    pub_hex = Base.encode16(pub, case: :lower)
    {:ok, authority} = Protocol.pin_authority(@room, pub_hex)

    {:ok, pid} =
      Replica.start_link(
        [name: nil, authority: authority, engine_version: @engine_version] ++ opts
      )

    {pid, authority, priv}
  end

  defp train_body(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "series:2",
        "series_id" => "series",
        "round" => 2,
        "rounds" => 3,
        "phase" => "train",
        "workload" => "campaign_self_play",
        "start_seed" => 105,
        "chunk_size" => 1,
        "chunk_count" => 5,
        "engine_version" => @engine_version,
        "model_revision" => @revision,
        "simulations" => 1,
        "ascension" => 13,
        "width" => 32,
        "heads" => 4,
        "layers" => 2,
        "learning_rate" => 0.001,
        "eval_runs" => 0,
        "character" => "all",
        "strategic_replay_rounds" => 1,
        "tactical_replay_rounds" => 3,
        "label" => "Wide model"
      },
      overrides
    )
  end

  defp delta_messages(replica, sync_message, limit \\ 256) do
    Stream.unfold({nil, false}, fn
      {_cursor, true} ->
        nil

      {cursor, false} ->
        {:ok, messages, next_cursor} = Replica.delta_chunk(replica, sync_message, cursor, limit)
        {messages, {next_cursor, next_cursor == nil}}
    end)
    |> Enum.concat()
  end

  defp sample_summary(overrides \\ %{}) do
    Map.merge(
      %{
        "count" => 1,
        "wins" => 1,
        "losses" => 0,
        "truncated" => 0,
        "hp" => 40,
        "decisions" => 25,
        "act_ii" => 1,
        "act_iii" => 1,
        "total_floors" => 15,
        "combats" => 5,
        "combat_wins" => 5,
        "combat_hp" => 40,
        "combat_deck_size" => 20,
        "card_claims" => 4,
        "card_skips" => 1
      },
      overrides
    )
  end

  defp training_report(manifest_id, priv) do
    {:ok, report} =
      Protocol.sign_admin(
        "training",
        %{
          "manifest_id" => manifest_id,
          "model_revision" => String.duplicate("b", 64),
          "initial_loss" => 1,
          "examples" => 3,
          "optimizer_steps" => 3,
          "epochs" => [[1, 1], [0.9, 1], [0.8, 1]],
          "analytics_revision" => String.duplicate("c", 64),
          "strategic_initial_loss" => 0,
          "strategic_epochs" => [],
          "strategic_examples" => 0,
          "strategic_optimizer_steps" => 0
        },
        @room,
        priv,
        2_000
      )

    report
  end

  test "enforces engine version, Ed25519 signatures, and manifest conflict detection" do
    {pid, _authority, priv} = setup_replica()

    {:ok, manifest} = Protocol.sign_admin("manifest", train_body(), @room, priv, 1_000)
    assert {:ok, :applied} = Replica.apply_message(pid, manifest)
    assert {:ok, :duplicate} = Replica.apply_message(pid, manifest)

    {:ok, wrong_engine} =
      Protocol.sign_admin(
        "manifest",
        train_body(%{
          "id" => "series:1",
          "round" => 1,
          "start_seed" => 100,
          "engine_version" => "other"
        }),
        @room,
        priv,
        1_001
      )

    assert {:error, :engine_version_mismatch} = Replica.apply_message(pid, wrong_engine)

    {:ok, conflicting} =
      Protocol.sign_admin("manifest", train_body(%{"label" => "Different"}), @room, priv, 1_002)

    assert {:error, :manifest_conflict} = Replica.apply_message(pid, conflicting)
  end

  test "relative-TTL leases work identically under skewed local clocks and clear on result" do
    {pid, _authority, priv} = setup_replica()
    {:ok, manifest} = Protocol.sign_admin("manifest", train_body(), @room, priv, 1_000)
    assert {:ok, :applied} = Replica.apply_message(pid, manifest)

    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => manifest["id"],
        "chunk_index" => 0,
        "peer_id" => "worker-a",
        "ttl_ms" => Protocol.max_lease_ms()
      })

    now = 7_201_000
    assert {:ok, :applied} = Replica.apply_message(pid, claim, now)
    assert [lease] = Replica.leases(pid, manifest["id"], now)
    assert lease["expires_at"] == now + Protocol.max_lease_ms()
    refute Replica.available?(pid, manifest["id"], 0, now + Protocol.max_lease_ms() - 1)
    assert Replica.available?(pid, manifest["id"], 0, now + Protocol.max_lease_ms())

    # Shorter/older claim does not overwrite longer lease
    {:ok, shorter} =
      Protocol.wire_message("claim", %{
        "manifest_id" => manifest["id"],
        "chunk_index" => 0,
        "peer_id" => "worker-b",
        "ttl_ms" => 1_000
      })

    assert {:ok, :duplicate} = Replica.apply_message(pid, shorter, now)

    # Accepting result clears lease and detects digest/summary conflicts
    {:ok, result} =
      Protocol.wire_message("result", %{
        "manifest_id" => manifest["id"],
        "chunk_index" => 0,
        "peer_id" => "worker-a",
        "digest" => @revision,
        "summary" => sample_summary()
      })

    assert {:ok, :applied} = Replica.apply_message(pid, result, now + 100)
    assert [] = Replica.leases(pid, manifest["id"], now + 100)
    refute Replica.available?(pid, manifest["id"], 0, now + 100_000)
    assert {:ok, :duplicate} = Replica.apply_message(pid, result, now + 200)

    assert {:error, :digest_conflict} =
             Replica.apply_message(pid, %{result | "digest" => String.duplicate("b", 64)})

    assert {:error, :summary_conflict} =
             Replica.apply_message(pid, %{result | "summary" => sample_summary(%{"hp" => 12})})
  end

  test "lifecycle revisions are monotonic and pause blocks new claims" do
    {pid, _authority, priv} = setup_replica()
    {:ok, manifest} = Protocol.sign_admin("manifest", train_body(), @room, priv, 1_000)
    assert {:ok, :applied} = Replica.apply_message(pid, manifest)

    {:ok, pause} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => manifest["id"], "status" => "paused", "revision" => 2},
        @room,
        priv
      )

    {:ok, stale} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => manifest["id"], "status" => "active", "revision" => 1},
        @room,
        priv
      )

    assert {:ok, :applied} = Replica.apply_message(pid, pause)
    assert {:ok, :duplicate} = Replica.apply_message(pid, stale)

    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => manifest["id"],
        "chunk_index" => 1,
        "peer_id" => "worker-a",
        "ttl_ms" => 5_000
      })

    assert {:ok, :duplicate} = Replica.apply_message(pid, claim, 2_000)
  end

  test "anti-entropy inventory and delta synchronize manifests, lifecycles, results, and training" do
    {sender, authority, priv} = setup_replica()

    {:ok, receiver} =
      Replica.start_link(name: nil, authority: authority, engine_version: @engine_version)

    {:ok, manifest} = Protocol.sign_admin("manifest", train_body(), @room, priv, 1_000)

    report = training_report(manifest["id"], priv)

    {:ok, eval_manifest} =
      Protocol.sign_admin(
        "manifest",
        train_body(%{
          "id" => Protocol.eval_id("series", 2),
          "phase" => "eval",
          "eval_runs" => 8,
          "eval_start_seed" => 115,
          "start_seed" => 115,
          "chunk_count" => 8,
          "model_revision" => report["model_revision"]
        }),
        @room,
        priv,
        3_000
      )

    {:ok, result} =
      Protocol.wire_message("result", %{
        "manifest_id" => manifest["id"],
        "chunk_index" => 2,
        "peer_id" => "worker-a",
        "digest" => @revision,
        "summary" => sample_summary()
      })

    assert {:ok, :applied} = Replica.apply_message(sender, manifest)
    assert {:ok, :applied} = Replica.apply_message(sender, result)
    assert {:ok, :applied} = Replica.apply_message(sender, report)
    assert {:ok, :applied} = Replica.apply_message(sender, eval_manifest)

    # Reject training report on eval manifest
    {:ok, bad_report} =
      Protocol.sign_admin(
        "training",
        Map.put(
          Map.drop(report, ["signature", "room", "type", "protocol_version"]),
          "manifest_id",
          eval_manifest["id"]
        ),
        @room,
        priv,
        3_100
      )

    assert {:error, :unexpected_training_report} = Replica.apply_message(sender, bad_report)

    # Full catch-up from empty receiver
    missing = delta_messages(sender, Replica.inventory(receiver))
    assert length(missing) == 4

    for msg <- missing do
      assert {:ok, :applied} = Replica.apply_message(receiver, msg)
    end

    assert [] = delta_messages(sender, Replica.inventory(receiver))

    # Partial catch-up: receiver has manifest only -> gets only result + report
    {:ok, partial} =
      Replica.start_link(name: nil, authority: authority, engine_version: @engine_version)

    assert {:ok, :applied} = Replica.apply_message(partial, manifest)
    partial_delta = delta_messages(sender, Replica.inventory(partial))
    assert Enum.map(partial_delta, & &1["type"]) == ["result", "training", "manifest"]
  end

  test "delta_chunk orders manifests and stages deterministically across bounded pages" do
    {sender, authority, priv} = setup_replica()

    {:ok, receiver} =
      Replica.start_link(name: nil, authority: authority, engine_version: @engine_version)

    {:ok, m1} =
      Protocol.sign_admin("manifest", train_body(%{"chunk_count" => 4}), @room, priv, 1_000)

    {:ok, m2} =
      Protocol.sign_admin(
        "manifest",
        train_body(%{
          "id" => Protocol.round_id("series", 3),
          "round" => 3,
          "start_seed" => 112,
          "chunk_count" => 4
        }),
        @room,
        priv,
        1_100
      )

    assert {:ok, :applied} = Replica.apply_message(sender, m1)
    assert {:ok, :applied} = Replica.apply_message(sender, m2)

    for m <- [m1, m2], idx <- 0..3 do
      {:ok, r} =
        Protocol.wire_message("result", %{
          "manifest_id" => m["id"],
          "chunk_index" => idx,
          "peer_id" => "worker-a",
          "digest" => @revision,
          "summary" => sample_summary()
        })

      assert {:ok, :applied} = Replica.apply_message(sender, r)
    end

    for {m, at} <- [{m1, 1_200}, {m2, 1_300}] do
      {:ok, lifecycle} =
        Protocol.sign_admin(
          "lifecycle",
          %{"manifest_id" => m["id"], "status" => "paused", "revision" => 1},
          @room,
          priv,
          at
        )

      assert {:ok, :applied} = Replica.apply_message(sender, lifecycle)
      assert {:ok, :applied} = Replica.apply_message(sender, training_report(m["id"], priv))
    end

    inv = Replica.inventory(receiver)
    streamed = delta_messages(sender, inv, 1)

    assert Enum.map(streamed, &{&1["manifest_id"] || &1["id"], &1["type"], &1["chunk_index"]}) ==
             for(
               m <- Enum.sort_by([m1, m2], & &1["id"]),
               item <-
                 [{m["id"], "manifest", nil}, {m["id"], "lifecycle", nil}] ++
                   for(idx <- 0..3, do: {m["id"], "result", idx}) ++
                   [{m["id"], "training", nil}],
               do: item
             )

    assert streamed == delta_messages(sender, inv, 3)
  end

  test "delta_chunk preserves holes and sends only missing sparse results" do
    {sender, authority, priv} = setup_replica()

    {:ok, receiver} =
      Replica.start_link(name: nil, authority: authority, engine_version: @engine_version)

    {:ok, manifest} =
      Protocol.sign_admin("manifest", train_body(%{"chunk_count" => 4}), @room, priv, 1_000)

    assert {:ok, :applied} = Replica.apply_message(sender, manifest)

    results =
      for idx <- [0, 2] do
        {:ok, result} =
          Protocol.wire_message("result", %{
            "manifest_id" => manifest["id"],
            "chunk_index" => idx,
            "peer_id" => "worker-a",
            "digest" => @revision,
            "summary" => sample_summary()
          })

        assert {:ok, :applied} = Replica.apply_message(sender, result)
        result
      end

    assert [manifest | results] == delta_messages(sender, Replica.inventory(receiver), 1)

    assert {:ok, :applied} = Replica.apply_message(receiver, manifest)
    assert {:ok, :applied} = Replica.apply_message(receiver, hd(results))
    assert [List.last(results)] == delta_messages(sender, Replica.inventory(receiver), 1)
  end

  test "completed and canceled manifests clear leases and expose compact metadata projections" do
    {pid, _authority, priv} = setup_replica()

    {:ok, m} =
      Protocol.sign_admin("manifest", train_body(%{"chunk_count" => 2}), @room, priv, 1_000)

    assert {:ok, :applied} = Replica.apply_message(pid, m)

    for idx <- 0..1 do
      {:ok, claim} =
        Protocol.wire_message("claim", %{
          "manifest_id" => m["id"],
          "chunk_index" => idx,
          "peer_id" => "worker-a",
          "ttl_ms" => 5_000
        })

      assert {:ok, :applied} = Replica.apply_message(pid, claim, 1_000)
    end

    assert length(Replica.active_leases(pid, 2_000)) == 2
    assert Replica.next_lease_expiry(pid, @engine_version, %{m["id"] => 1_000}, 2_000) == 6_000

    for idx <- 0..1 do
      {:ok, r} =
        Protocol.wire_message("result", %{
          "manifest_id" => m["id"],
          "chunk_index" => idx,
          "peer_id" => "worker-a",
          "digest" => @revision,
          "summary" => sample_summary()
        })

      assert {:ok, :applied} = Replica.apply_message(pid, r)
    end

    assert Replica.active_leases(pid, 2_000) == []
    assert Replica.manifest_count(pid) == 1

    meta = Replica.get_manifest_meta(pid, m["id"])
    assert meta.result_count == 2
    refute Map.has_key?(meta, :results)
    refute Map.has_key?(meta, :leases)
  end

  test "signed lifecycle reissue_chunks makes announced chunks claimable again and deduplicates late results" do
    test = self()
    {pid, authority, priv} = setup_replica(emit: &send(test, {:change, &1}))

    {:ok, m} =
      Protocol.sign_admin("manifest", train_body(%{"chunk_count" => 2}), @room, priv, 1_000)

    assert {:ok, :applied} = Replica.apply_message(pid, m)
    assert {:ok, :duplicate} = Replica.apply_message(pid, m)

    assert_receive {:change,
                    %{"changes" => [%{"message" => ^m, "lifecycle" => %{"revision" => 0}}]}}

    {:ok, r0} =
      Protocol.wire_message("result", %{
        "manifest_id" => m["id"],
        "chunk_index" => 0,
        "peer_id" => "vanished-worker",
        "digest" => @revision,
        "summary" => sample_summary()
      })

    premature = Map.put(r0, "reissue_revision", 1)
    assert {:ok, :ignored} = Replica.apply_message(pid, premature, 900)
    assert Replica.get_manifest_meta(pid, m["id"]).result_count == 0
    assert {:ok, :applied} = Replica.apply_message(pid, r0, 1_000)
    assert {:ok, :ignored} = Replica.apply_message(pid, premature, 1_100)
    assert_receive {:change, %{"changes" => [%{"message" => ^r0}]}}
    refute Replica.available?(pid, m["id"], 0, 2_000)

    # Admin reissues chunk 0 after its producer vanished before bytes were retrieved.
    {:ok, reissue} =
      Protocol.sign_admin(
        "lifecycle",
        %{
          "manifest_id" => m["id"],
          "status" => "active",
          "revision" => 1,
          "reissue_chunks" => [0]
        },
        @room,
        priv
      )

    assert {:ok, :applied} = Replica.apply_message(pid, reissue, 2_000)
    assert {:ok, :duplicate} = Replica.apply_message(pid, reissue, 2_000)

    assert_receive {:change,
                    %{"changes" => [%{"lifecycle" => ^reissue, "reissue_chunks" => [0]}]}}

    assert Replica.available?(pid, m["id"], 0, 2_000)

    other_result = %{r0 | "chunk_index" => 1}
    unauthorized = Map.put(other_result, "reissue_revision", 1)
    assert {:ok, :ignored} = Replica.apply_message(pid, unauthorized, 2_000)

    # A late joiner initially gets the old result along with the open reissue.
    {:ok, joining} =
      Replica.start_link(name: nil, authority: authority, engine_version: @engine_version)

    assert [^m, ^reissue, ^r0] = delta_messages(pid, Replica.inventory(joining))
    for message <- [m, reissue, r0], do: Replica.apply_message(joining, message)
    assert Replica.available?(joining, m["id"], 0, 2_000)

    # A surviving worker can claim chunk 0 and return the recomputed result.
    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => m["id"],
        "chunk_index" => 0,
        "peer_id" => "survivor-worker",
        "ttl_ms" => 5_000
      })

    assert {:ok, :applied} = Replica.apply_message(pid, claim, 2_100)
    assert {:ok, :duplicate} = Replica.apply_message(pid, claim, 2_100)

    assert_receive {:change,
                    %{
                      "changes" => [
                        %{"message" => ^claim, "leases" => [%{"expires_at" => 7_100}]}
                      ]
                    }}

    refute Replica.available?(pid, m["id"], 0, 2_200)
    assert {:ok, :duplicate} = Replica.apply_message(pid, r0, 2_300)
    assert_receive {:change, %{"changes" => [%{"message" => ^r0, "duplicate" => true}]}}
    assert [%{"peer_id" => "survivor-worker"}] = Replica.leases(pid, m["id"], 2_300)

    {:ok, r0_recomputed} =
      Protocol.wire_message("result", %{
        "manifest_id" => m["id"],
        "chunk_index" => 0,
        "peer_id" => "survivor-worker",
        "reissue_revision" => 1,
        "digest" => @revision,
        "summary" => sample_summary()
      })

    assert {:ok, :reissued} = Replica.apply_message(pid, r0_recomputed, 2_500)

    assert_receive {:change,
                    %{
                      "changes" => [
                        %{"message" => ^r0_recomputed, "reissue_chunks" => [], "leases" => []}
                      ]
                    }}

    refute Replica.available?(pid, m["id"], 0, 10_000)
    assert Replica.get_manifest_meta(pid, m["id"]).result_count == 1

    assert {:ok, [^r0_recomputed], nil} = Replica.delta_chunk(pid, Replica.inventory(joining))
    assert {:ok, :reissued} = Replica.apply_message(joining, r0_recomputed)
    assert Replica.inventory(pid) == Replica.inventory(joining)
    assert [] = delta_messages(joining, Replica.inventory(pid))

    assert {:ok, :applied} = Replica.apply_message(pid, other_result, 2_800)
    assert_receive {:change, %{"changes" => [%{"message" => ^other_result}]}}
    assert {:ok, :ignored} = Replica.apply_message(pid, unauthorized, 2_900)

    # Original producer returning late is deduplicated and counted once.
    assert {:ok, :duplicate} = Replica.apply_message(pid, r0, 3_000)
    assert_receive {:change, %{"changes" => [%{"message" => ^r0, "duplicate" => true}]}}
    assert Replica.get_manifest_meta(pid, m["id"]).result_count == 2

    {:ok, reissue_again} =
      Protocol.sign_admin(
        "lifecycle",
        %{
          "manifest_id" => m["id"],
          "status" => "active",
          "revision" => 2,
          "reissue_chunks" => [0]
        },
        @room,
        priv
      )

    assert {:ok, :applied} = Replica.apply_message(pid, reissue_again, 4_000)

    assert_receive {:change,
                    %{"changes" => [%{"message" => ^reissue_again, "reissue_chunks" => [0]}]}}

    assert {:ok, :applied} = Replica.apply_message(pid, claim, 4_100)
    assert_receive {:change, %{"changes" => [%{"message" => ^claim}]}}
    report = training_report(m["id"], priv)
    assert {:ok, :applied} = Replica.apply_message(pid, report, 4_200)
    assert {:ok, :duplicate} = Replica.apply_message(pid, report, 4_200)

    assert_receive {:change,
                    %{
                      "changes" => [
                        %{"message" => ^report, "reissue_chunks" => [], "leases" => []}
                      ]
                    }}

    after_training = %{r0_recomputed | "reissue_revision" => 2}
    assert {:ok, :duplicate} = Replica.apply_message(pid, after_training, 4_300)

    assert_receive {:change,
                    %{"changes" => [%{"message" => ^after_training, "duplicate" => true}]}}

    assert Replica.get_manifest(pid, m["id"]).results == %{0 => r0_recomputed, 1 => other_result}

    refute_receive {:change, _}, 0
  end

  test "catch-up accepts a missing historical result after a later signed lifecycle" do
    {sender, authority, priv} = setup_replica()

    {:ok, manifest} = Protocol.sign_admin("manifest", train_body(), @room, priv, 1_000)
    id = manifest["id"]

    {:ok, reissue} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => id, "status" => "active", "revision" => 1, "reissue_chunks" => [0]},
        @room,
        priv
      )

    {:ok, pause} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => id, "status" => "paused", "revision" => 2},
        @room,
        priv
      )

    {:ok, result} =
      Protocol.wire_message("result", %{
        "manifest_id" => id,
        "chunk_index" => 0,
        "peer_id" => "worker",
        "reissue_revision" => 1,
        "digest" => @revision,
        "summary" => sample_summary()
      })

    for message <- [manifest, reissue, result, pause] do
      assert {:ok, :applied} = Replica.apply_message(sender, message)
    end

    {:ok, receiver} =
      Replica.start_link(name: nil, authority: authority, engine_version: @engine_version)

    assert [^manifest, ^pause, ^result] =
             delta_messages(sender, Replica.inventory(receiver))

    for message <- [manifest, pause, result] do
      assert {:ok, :applied} = Replica.apply_message(receiver, message)
    end

    assert Replica.get_manifest(receiver, id) == Replica.get_manifest(sender, id)
  end
end
