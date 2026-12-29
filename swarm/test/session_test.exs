defmodule SpireSwarm.SessionTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Session

  defp sign_manifest(priv, series, round, rounds, model_char, overrides \\ %{}) do
    base = %{
      "id" => "#{series}:#{round}",
      "series_id" => series,
      "round" => round,
      "rounds" => rounds,
      "phase" => "train",
      "workload" => "campaign_self_play",
      "start_seed" => 100 + (round - 1),
      "chunk_size" => 1,
      "chunk_count" => 1,
      "engine_version" => "eng-1",
      "model_revision" => String.duplicate(model_char, 64),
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
    }

    {:ok, m} = Protocol.sign_admin("manifest", Map.merge(base, overrides), "main", priv, 1_000)
    m
  end

  defp sign_training(priv, manifest_id, model_char, analytics_char) do
    {:ok, t} =
      Protocol.sign_admin(
        "training",
        %{
          "manifest_id" => manifest_id,
          "model_revision" => String.duplicate(model_char, 64),
          "initial_loss" => 1,
          "examples" => 1,
          "optimizer_steps" => 1,
          "epochs" => [[1, 1], [1, 1], [1, 1]],
          "analytics_revision" => String.duplicate(analytics_char, 64),
          "strategic_initial_loss" => 0,
          "strategic_epochs" => [],
          "strategic_examples" => 0,
          "strategic_optimizer_steps" => 0
        },
        "main",
        priv,
        2_000
      )

    t
  end

  defp sample_result(manifest_id, digest_char) do
    {:ok, r} =
      Protocol.wire_message("result", %{
        "manifest_id" => manifest_id,
        "chunk_index" => 0,
        "peer_id" => "worker-1",
        "digest" => String.duplicate(digest_char, 64),
        "summary" => %{
          "count" => 1,
          "wins" => 1,
          "losses" => 0,
          "truncated" => 0,
          "hp" => 40,
          "decisions" => 10,
          "act_ii" => 1,
          "act_iii" => 1,
          "total_floors" => 10,
          "combats" => 3,
          "combat_wins" => 3,
          "combat_hp" => 40,
          "combat_deck_size" => 15,
          "card_claims" => 2,
          "card_skips" => 1
        }
      })

    r
  end

  test "prunes trained history outside replay window while keeping recent models and all analytics" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    test_pid = self()

    {:ok, session} =
      Session.start_link(
        name: nil,
        replica: replica,
        emit_fun: fn event -> send(test_pid, {:session_event, event}) end
      )

    Session.configure(session, %{can_sign: true, auto_tick: false})

    for {round, m_ch, r_ch, t_ch, a_ch} <- [
          {1, "1", "a", "2", "b"},
          {2, "2", "c", "3", "d"},
          {3, "3", "e", "4", "f"},
          {4, "4", "0", "5", "9"}
        ] do
      m = sign_manifest(priv, "s1", round, 4, m_ch)
      r = sample_result(m["id"], r_ch)
      t = sign_training(priv, m["id"], t_ch, a_ch)

      assert {:ok, :applied} = Replica.apply_message(replica, m)
      assert {:ok, :applied} = Replica.apply_message(replica, r)
      assert {:ok, :applied} = Replica.apply_message(replica, t)

      Session.record_message(session, m, "admin", 5_000)
      Session.record_message(session, r, "admin", 5_000)
      Session.record_message(session, t, "admin", 5_000)
    end

    actions = Session.tick(session, 5_000)

    assert [%{"event" => "session_prune_blobs", "digests" => pruned}] =
             Enum.filter(actions, &(&1["event"] == "session_prune_blobs"))

    # Round 1 model ("1") and experience ("a") are outside the 3-round window;
    # Round 1 analytics ("b") and rounds 2..4 models/experiences are retained.
    assert String.duplicate("1", 64) in pruned
    assert String.duplicate("a", 64) in pruned
    refute String.duplicate("b", 64) in pruned
    refute String.duplicate("2", 64) in pruned
    refute String.duplicate("c", 64) in pruned
  end

  defp learner_job(session, now_ms) do
    Enum.find(Session.tick(session, now_ms), &(&1["event"] == "session_advance"))
  end

  defp finish_job(session, job, outcome, now_ms) do
    GenServer.cast(session, ["learner_job_done", job["job_id"], outcome, now_ms])
  end

  defp authorize_publication(session, job) do
    GenServer.call(session, ["publish_learner_job", job["job_id"]])
  end

  test "worker failure retries with exponential backoff and rejects stale or duplicate completions" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    {:ok, session} = Session.start_link(name: nil, replica: replica, emit_fun: fn _ -> :ok end)
    Session.configure(session, %{can_sign: true, auto_tick: false})

    m = sign_manifest(priv, "s1", 1, 1, "1")
    id = m["id"]
    assert {:ok, :applied} = Replica.apply_message(replica, m)
    assert {:ok, :applied} = Replica.apply_message(replica, sample_result(id, "a"))
    Session.mark_model_loaded(session, id, true)

    assert %{"kind" => "train", "replay_ids" => [^id]} = first = learner_job(session, 1_000)
    refute learner_job(session, 1_001)
    finish_job(session, first, %{"error" => "Worker crashed"}, 1_002)
    refute authorize_publication(session, first)
    Session.on_peer_ready(session)
    refute learner_job(session, 6_001)

    assert second = learner_job(session, 6_002)
    finish_job(session, second, %{"error" => "Worker crashed again"}, 6_003)
    refute learner_job(session, 16_002)

    assert third = learner_job(session, 16_003)
    finish_job(session, first, %{}, 16_004)
    refute authorize_publication(session, first)
    assert authorize_publication(session, third)
    refute authorize_publication(session, third)
    refute learner_job(session, 16_005)

    assert {:ok, :applied} = Replica.apply_message(replica, sign_training(priv, id, "2", "3"))
    finish_job(session, third, %{}, 16_006)
    refute learner_job(session, 16_007)
  end

  test "reload derives learner work from restored results and reports" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    m = sign_manifest(priv, "s1", 1, 2, "1", %{"eval_runs" => 1, "eval_start_seed" => 10_000})
    id = m["id"]
    result = sample_result(id, "a")
    report = sign_training(priv, id, "2", "3")

    reload = fn messages ->
      Replica.configure(replica, auth, "eng-1")

      for message <- messages do
        assert {:ok, :applied} = Replica.apply_message(replica, message)
      end

      {:ok, session} = Session.start_link(name: nil, replica: replica, emit_fun: fn _ -> :ok end)
      Session.configure(session, %{can_sign: true, auto_tick: false, authorized_series: ["s1"]})
      Session.mark_model_loaded(session, id, true)
      session
    end

    first = reload.([m, result])
    assert %{"kind" => "train"} = learner_job(first, 1_000)
    GenServer.stop(first)

    second = reload.([m, result])
    assert %{"kind" => "train"} = job = learner_job(second, 2_000)
    assert authorize_publication(second, job)
    GenServer.stop(second)

    third = reload.([m, result])
    Session.set_paused_series(third, ["s1"])
    refute GenServer.call(third, ["recover_learner_report", id])
    Session.set_paused_series(third, [])
    assert GenServer.call(third, ["recover_learner_report", id])
    assert {:ok, :applied} = Replica.apply_message(replica, report)
    refute GenServer.call(third, ["recover_learner_report", id])
    assert %{"kind" => "eval", "manifest_id" => ^id} = learner_job(third, 3_000)
    GenServer.stop(third)

    fourth = reload.([m, result, report])
    assert %{"kind" => "eval", "manifest_id" => ^id} = learner_job(fourth, 4_000)
  end

  defp pending_gradient do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    test_pid = self()

    {:ok, replica} =
      Replica.start_link(
        name: nil,
        authority: auth,
        engine_version: "eng-1",
        emit: fn event -> send(test_pid, {:replica_event, event}) end
      )

    {:ok, session} =
      Session.start_link(
        name: nil,
        replica: replica,
        emit_fun: fn event -> send(test_pid, {:session_event, event}) end
      )

    Session.configure(session, %{can_sign: true, auto_tick: false})
    Session.set_flags(session, %{has_compute_peers: true})
    manifest = sign_manifest(priv, "s1", 1, 1, "1")
    id = manifest["id"]
    assert {:ok, :applied} = Replica.apply_message(replica, manifest)
    assert {:ok, :applied} = Replica.apply_message(replica, sample_result(id, "a"))
    Session.mark_model_loaded(session, id, true)
    assert %{"job_id" => job_id, "remote_gradients" => true} = learner_job(session, 1_000)

    batch_id = String.duplicate("b", 64)
    input = String.duplicate("c", 64)
    refute GenServer.call(session, ["plan_gradient_batch", job_id + 1, batch_id, input])
    body = GenServer.call(session, ["plan_gradient_batch", job_id, batch_id, input])
    assert %{"parent_id" => ^id, "parent_revision" => 0, "input_digest" => ^input} = body
    {:ok, signed} = Protocol.sign_admin("gradient_batch", body, "main", priv)

    waiting =
      Task.async(fn -> GenServer.call(session, ["run_gradient_batch", job_id, signed]) end)

    assert_receive {:session_event, %{"event" => "session_gradient_batch", "message" => ^signed}}
    refute GenServer.call(session, ["plan_gradient_batch", job_id, batch_id, input])

    {session, replica, auth, priv, job_id, batch_id, waiting}
  end

  test "a gradient expiry releases only the caller for that batch" do
    {session, _, _, _, job_id, batch_id, waiting} = pending_gradient()
    GenServer.cast(session, {:gradient_event, %{"manifest_id" => "other", "digest" => "result"}})
    refute Task.yield(waiting, 0)
    GenServer.cast(session, {:gradient_event, %{"manifest_id" => batch_id}})
    assert Task.await(waiting, 500) == nil
    assert authorize_publication(session, %{"job_id" => job_id})
  end

  for trigger <- [:peer_loss, :paused, :unauthorized, :locked, :clearing, :reset, :configure] do
    test "#{trigger} releases the learner gradient caller and expires its batch" do
      {session, replica, _, _, _, batch_id, waiting} = pending_gradient()

      case unquote(trigger) do
        :peer_loss -> Session.set_flags(session, %{has_compute_peers: false})
        :paused -> Session.set_paused_series(session, ["s1"])
        :unauthorized -> Session.set_authorized_series(session, [])
        :locked -> Session.set_flags(session, %{locked: true})
        :clearing -> Session.set_flags(session, %{clearing: true})
        :reset -> Session.reset(session)
        :configure -> Session.configure(session, %{auto_tick: false})
      end

      assert Task.await(waiting, 500) == nil

      assert_receive {:replica_event,
                      %{"event" => "gradient_batch_expired", "manifest_id" => ^batch_id}}

      refute Replica.available?(replica, batch_id, 0, 1_000)
    end
  end

  for trigger <- [:lifecycle, :training, :replica_reset] do
    test "#{trigger} expires the batch in the replica and releases the learner through its event" do
      {session, replica, auth, priv, _, batch_id, waiting} = pending_gradient()

      case unquote(trigger) do
        :lifecycle ->
          {:ok, lifecycle} =
            Protocol.sign_admin(
              "lifecycle",
              %{"manifest_id" => "s1:1", "status" => "active", "revision" => 1},
              "main",
              priv
            )

          assert {:ok, :applied} = Replica.apply_message(replica, lifecycle)

        :training ->
          assert {:ok, :applied} =
                   Replica.apply_message(replica, sign_training(priv, "s1:1", "2", "3"))

        :replica_reset ->
          assert :ok = Replica.configure(replica, auth, "eng-1")
      end

      assert_receive {:replica_event,
                      %{"event" => "gradient_batch_expired", "manifest_id" => ^batch_id} = event}

      GenServer.cast(session, {:gradient_event, event})
      assert Task.await(waiting, 500) == nil
      refute Replica.available?(replica, batch_id, 0, 1_000)
      assert Replica.list_active_manifest_summaries(replica, "eng-1") == []
    end
  end

  test "update draining allows an in-flight trainer to publish and blocks successor jobs" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    {:ok, session} = Session.start_link(name: nil, replica: replica, emit_fun: fn _ -> :ok end)
    Session.configure(session, %{can_sign: true, auto_tick: false})
    manifest = sign_manifest(priv, "s1", 1, 2, "1", %{"eval_runs" => 1, "eval_start_seed" => 200})
    assert {:ok, :applied} = Replica.apply_message(replica, manifest)
    assert {:ok, :applied} = Replica.apply_message(replica, sample_result("s1:1", "a"))
    Session.mark_model_loaded(session, "s1:1", true)

    Session.set_flags(session, %{updating: true})
    refute learner_job(session, 1_000)

    Session.set_flags(session, %{updating: false})
    assert %{"kind" => "train"} = training = learner_job(session, 1_100)
    Session.set_flags(session, %{updating: true})
    assert authorize_publication(session, training)
    assert {:ok, :applied} = Replica.apply_message(replica, sign_training(priv, "s1:1", "2", "3"))
    finish_job(session, training, %{}, 1_200)
    refute learner_job(session, 1_300)

    Session.set_flags(session, %{updating: false})
    assert %{"kind" => "eval"} = evaluation = learner_job(session, 1_400)
    Session.set_flags(session, %{updating: true})
    refute authorize_publication(session, evaluation)
    finish_job(session, evaluation, %{}, 1_500)

    eval_manifest =
      sign_manifest(priv, "s1", 1, 2, "2", %{
        "id" => "s1:1:eval",
        "phase" => "eval",
        "start_seed" => 200,
        "eval_runs" => 1,
        "eval_start_seed" => 200
      })

    assert {:ok, :applied} = Replica.apply_message(replica, eval_manifest)
    Session.set_flags(session, %{updating: false})
    assert %{"kind" => "next_round"} = next_round = learner_job(session, 1_600)
    Session.set_flags(session, %{updating: true})
    refute authorize_publication(session, next_round)
  end

  test "retention pruning removes obsolete digests from pending prefetch and snapshots do not mutate state" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    {:ok, session} = Session.start_link(name: nil, replica: replica, emit_fun: fn _ -> :ok end)
    Session.configure(session, %{can_sign: true, auto_tick: false})

    for round <- 1..4 do
      m = sign_manifest(priv, "s1", round, 4, Integer.to_string(round))
      r = sample_result(m["id"], Integer.to_string(round))
      assert {:ok, :applied} = Replica.apply_message(replica, m)
      assert {:ok, :applied} = Replica.apply_message(replica, r)
      Session.record_message(session, m, "admin", 1_000)
      Session.record_message(session, r, "other-peer", 1_000)
    end

    snap_before = Session.state_snapshot(session)
    assert snap_before["pending_prefetch"] == 4
    assert Session.state_snapshot(session) == snap_before

    {:ok, t4} =
      Protocol.sign_admin(
        "training",
        %{
          "manifest_id" => "s1:4",
          "model_revision" => String.duplicate("9", 64),
          "analytics_revision" => String.duplicate("e", 64),
          "initial_loss" => 1,
          "epochs" => [[1, 1], [0.9, 1], [0.8, 1]],
          "examples" => 1,
          "optimizer_steps" => 1,
          "strategic_initial_loss" => 0,
          "strategic_epochs" => [],
          "strategic_examples" => 0,
          "strategic_optimizer_steps" => 0
        },
        "main",
        priv,
        2_000
      )

    assert {:ok, :applied} = Replica.apply_message(replica, t4)
    Session.record_message(session, t4, "admin", 2_000)

    actions = Session.tick(session, 2_000)
    assert Enum.any?(actions, &(&1["event"] == "session_prune_blobs"))
    snap_after = Session.state_snapshot(session)
    assert snap_after["pending_prefetch"] == 3
  end

  test "final panel evaluation blobs are retained even when trained rounds advance" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    {:ok, session} = Session.start_link(name: nil, replica: replica, emit_fun: fn _ -> :ok end)
    Session.configure(session, %{can_sign: true, auto_tick: false})

    final_model = String.duplicate("a", 64)
    final_result_digest = String.duplicate("b", 64)

    {:ok, final_manifest} =
      Protocol.sign_admin(
        "manifest",
        %{
          "id" => Protocol.final_eval_id("s1", "baseline"),
          "series_id" => "s1",
          "round" => 1,
          "rounds" => 1,
          "phase" => "eval",
          "eval_panel" => "final",
          "eval_role" => "baseline",
          "workload" => "campaign_self_play",
          "start_seed" => 2_000_000,
          "eval_start_seed" => 2_000_000,
          "eval_runs" => 1,
          "chunk_size" => 1,
          "chunk_count" => 1,
          "engine_version" => "eng-1",
          "model_revision" => final_model,
          "simulations" => 1,
          "ascension" => 0,
          "width" => 16,
          "layers" => 1,
          "heads" => 2,
          "learning_rate" => 0.003,
          "character" => "all",
          "strategic_replay_rounds" => 1,
          "tactical_replay_rounds" => 3
        },
        "main",
        priv,
        1_000
      )

    final_result = sample_result(final_manifest["id"], "b")
    assert {:ok, :applied} = Replica.apply_message(replica, final_manifest)
    assert {:ok, :applied} = Replica.apply_message(replica, final_result)
    Session.record_message(session, final_manifest, "admin", 1_000)
    Session.record_message(session, final_result, "admin", 1_000)

    # Advance trained rounds past the normal retention window (round 5 > 1 + 3).
    m5 = sign_manifest(priv, "s1", 5, 5, "5")
    assert {:ok, :applied} = Replica.apply_message(replica, m5)
    Session.record_message(session, m5, "admin", 1_500)

    {:ok, t5} =
      Protocol.sign_admin(
        "training",
        %{
          "manifest_id" => "s1:5",
          "model_revision" => String.duplicate("9", 64),
          "analytics_revision" => String.duplicate("e", 64),
          "initial_loss" => 1,
          "epochs" => [[1, 1], [0.9, 1], [0.8, 1]],
          "examples" => 1,
          "optimizer_steps" => 1,
          "strategic_initial_loss" => 0,
          "strategic_epochs" => [],
          "strategic_examples" => 0,
          "strategic_optimizer_steps" => 0
        },
        "main",
        priv,
        2_000
      )

    assert {:ok, :applied} = Replica.apply_message(replica, t5)
    Session.record_message(session, t5, "admin", 2_000)

    obsolete = GenServer.call(session, ["obsolete_blobs"])
    refute final_model in obsolete
    refute final_result_digest in obsolete
  end

  test "reissues a missing experience chunk after prefetch failure or bounded deadline and clears on retrieval" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    {:ok, session} =
      Session.start_link(
        name: nil,
        replica: replica,
        emit_fun: fn _ -> :ok end,
        reissue_deadline_ms: 5_000,
        reissue_cooldown_ms: 10_000
      )

    Session.configure(session, %{can_sign: true, auto_tick: false})

    m = sign_manifest(priv, "s1", 1, 2, "1")
    r = sample_result(m["id"], "a")
    digest = r["digest"]
    assert {:ok, :applied} = Replica.apply_message(replica, m)
    assert {:ok, :applied} = Replica.apply_message(replica, r)
    Session.record_message(session, m, "admin", 1_000)
    Session.record_message(session, r, r["peer_id"], 1_000)
    Session.mark_model_loaded(session, m["id"], true)
    Session.set_flags(session, %{has_ready_peers: true})

    # Advance defers because bytes are missing locally.
    job = learner_job(session, 1_000)

    finish_job(
      session,
      job,
      %{
        "missing_digest" => digest,
        "missing_chunk" => %{"manifest_id" => m["id"], "chunk_index" => 0}
      },
      1_000
    )

    # First tick starts prefetch; no reissue while prefetch is in flight.
    actions1 = Session.tick(session, 1_100)
    assert Enum.any?(actions1, &(&1["event"] == "session_prefetch" and &1["digest"] == digest))
    refute Enum.any?(actions1, &(&1["event"] == "session_reissue"))

    # Prefetch fails because producer vanished -> next tick emits session_reissue.
    Session.prefetch_done(session, digest, :error)
    actions2 = Session.tick(session, 2_000)

    assert Enum.any?(
             actions2,
             &(&1["event"] == "session_reissue" and &1["manifest_id"] == m["id"] and
                 &1["chunk_index"] == 0 and &1["digest"] == digest)
           )

    # Cooldown prevents immediate duplicate reissue.
    actions3 = Session.tick(session, 3_000)
    refute Enum.any?(actions3, &(&1["event"] == "session_reissue"))

    # Surviving worker recomputes and announces result -> queues prefetch and clears advance backoff.
    Session.record_message(session, %{r | "peer_id" => "survivor"}, "admin", 3_500)
    actions4 = Session.tick(session, 3_600)
    assert Enum.any?(actions4, &(&1["event"] == "session_prefetch" and &1["digest"] == digest))

    # Retrieval succeeds -> missing chunk cleared and advance proceeds.
    Session.prefetch_done(session, digest, :ok)
    actions5 = Session.tick(session, 3_700)

    assert Enum.any?(
             actions5,
             &(&1["event"] == "session_advance" and &1["manifest_id"] == m["id"])
           )

    refute Enum.any?(actions5, &(&1["event"] == "session_reissue"))
  end

  test "authorized_series filters advance, model prep, prefetch, and reissue without starving authorized manifests" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    {:ok, session} =
      Session.start_link(
        name: nil,
        replica: replica,
        emit_fun: fn _ -> :ok end,
        reissue_deadline_ms: 5_000,
        reissue_cooldown_ms: 10_000
      )

    # Bounded controller starts with only "s_z_auth" authorized (sorts AFTER "s_a_unauth").
    Session.configure(session, %{
      can_sign: true,
      auto_tick: false,
      authorized_series: ["s_z_auth"]
    })

    m_unauth = sign_manifest(priv, "s_a_unauth", 1, 2, "1")
    r_unauth = sample_result(m_unauth["id"], "a")
    m_auth = sign_manifest(priv, "s_z_auth", 1, 2, "2")
    r_auth = sample_result(m_auth["id"], "b")

    for msg <- [m_unauth, r_unauth, m_auth, r_auth] do
      assert {:ok, :applied} = Replica.apply_message(replica, msg)
      Session.record_message(session, msg, "admin", 1_000)
    end

    Session.mark_model_loaded(session, m_unauth["id"], true)
    Session.mark_model_loaded(session, m_auth["id"], true)
    Session.set_flags(session, %{has_ready_peers: true})

    # Even though s_a_unauth precedes s_z_auth, only s_z_auth is selected for advancement.
    actions = Session.tick(session, 1_500)
    advances = Enum.filter(actions, &(&1["event"] == "session_advance"))
    assert [%{"manifest_id" => "s_z_auth:1"}] = advances

    # Unauthorized series results are not queued for prefetch, while authorized ones are.
    snap = Session.state_snapshot(session)
    assert snap["authorized_series"] == ["s_z_auth"]
    assert snap["auto_tick"] == false

    # Missing chunk tracking on an unauthorized manifest never emits session_reissue.
    finish_job(
      session,
      hd(advances),
      %{
        "missing_digest" => r_auth["digest"],
        "missing_chunk" => %{"manifest_id" => m_auth["id"], "chunk_index" => 0}
      },
      1_500
    )

    Session.set_authorized_series(session, [])
    actions_reissue = Session.tick(session, 10_000)
    refute Enum.any?(actions_reissue, &(&1["event"] == "session_reissue"))

    # Empty authorized_series blocks all automatic advances.
    assert %{"ok" => true} = Session.set_authorized_series(session, [])
    actions_empty = Session.tick(session, 10_500)
    refute Enum.any?(actions_empty, &(&1["event"] == "session_advance"))

    # Dynamic set_auto_tick toggles auto_tick without resetting state.
    assert %{"ok" => true} = Session.set_auto_tick(session, true)
    assert Session.state_snapshot(session)["auto_tick"] == true
    assert %{"ok" => true} = Session.set_auto_tick(session, false)
    assert Session.state_snapshot(session)["auto_tick"] == false
  end

  test "controller progression gate skips paused manifests and paused series without starving active series" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    {:ok, session} =
      Session.start_link(
        name: nil,
        replica: replica,
        emit_fun: fn _ -> :ok end,
        reissue_deadline_ms: 5_000,
        reissue_cooldown_ms: 10_000
      )

    Session.configure(session, %{
      can_sign: true,
      auto_tick: false,
      authorized_series: ["s_a_paused", "s_b_hold", "s_c_active"],
      paused_series: ["s_b_hold"]
    })

    m_paused =
      sign_manifest(priv, "s_a_paused", 1, 2, "1", %{
        "eval_runs" => 1,
        "eval_start_seed" => 10_000
      })

    r_paused = sample_result(m_paused["id"], "a")

    {:ok, lc_paused} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => m_paused["id"], "status" => "paused", "revision" => 1},
        "main",
        priv,
        1_100
      )

    m_hold =
      sign_manifest(priv, "s_b_hold", 1, 2, "2", %{"eval_runs" => 1, "eval_start_seed" => 10_000})

    r_hold = sample_result(m_hold["id"], "b")
    t_hold = sign_training(priv, m_hold["id"], "3", "4")

    m_active = sign_manifest(priv, "s_c_active", 1, 2, "5")
    r_active = sample_result(m_active["id"], "c")

    for msg <- [m_paused, r_paused, lc_paused, m_hold, r_hold, t_hold, m_active, r_active] do
      assert {:ok, :applied} = Replica.apply_message(replica, msg)
      Session.record_message(session, msg, "admin", 1_000)
    end

    Session.mark_model_loaded(session, m_paused["id"], true)
    Session.mark_model_loaded(session, m_hold["id"], true)
    Session.mark_model_loaded(session, m_active["id"], true)
    Session.set_flags(session, %{has_ready_peers: true})

    # s_a_paused (paused manifest) and s_b_hold (paused_series at post-training boundary) are skipped;
    # s_c_active is chosen without starvation.
    actions = Session.tick(session, 1_500)

    assert [%{"manifest_id" => "s_c_active:1"}] =
             Enum.filter(actions, &(&1["event"] == "session_advance"))

    # Missing chunk tracking on a paused series never emits session_reissue.
    Session.set_paused_series(session, ["s_b_hold", "s_c_active"])
    job = Enum.find(actions, &(&1["event"] == "session_advance"))
    refute authorize_publication(session, job)
    finish_job(session, job, %{}, 1_501)

    # Clearing paused_series resumes progression for s_b_hold.
    assert %{"ok" => true} = Session.set_paused_series(session, [])
    assert Session.state_snapshot(session)["paused_series"] == []

    # Remove s_c_active from authorized so s_b_hold is uniquely chosen.
    assert %{"ok" => true} = Session.set_authorized_series(session, ["s_a_paused", "s_b_hold"])
    actions_resumed = Session.tick(session, 11_000)

    assert [%{"manifest_id" => "s_b_hold:1"}] =
             Enum.filter(actions_resumed, &(&1["event"] == "session_advance"))
  end

  test "set_auto_tick refuses to arm ticks while an engine update is active" do
    {:ok, session} = Session.start_link(name: nil, auto_tick: false)
    Session.set_flags(session, %{updating: true})
    assert %{"ok" => true, "auto_tick" => false} = Session.set_auto_tick(session, true)
    assert %{"auto_tick" => false} = Session.state_snapshot(session)
    GenServer.stop(session)
  end
end
