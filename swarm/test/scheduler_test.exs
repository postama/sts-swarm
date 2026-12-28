defmodule SpireSwarm.SchedulerTest do
  use ExUnit.Case, async: false

  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Scheduler

  defmodule TestSlotDriver do
    @behaviour SpireSwarm.Scheduler.SlotDriver

    @impl true
    def start_chunk(_scheduler, slot, job) do
      if pid = :persistent_term.get({__MODULE__, :observer}, nil) do
        send(pid, {:slot_started, slot, job})
      end

      :ok
    end

    @impl true
    def cancel_slot(_slot), do: :ok
  end

  defp sign_manifest(priv, overrides) do
    base = %{
      "id" => "s1:1",
      "series_id" => "s1",
      "round" => 1,
      "rounds" => 2,
      "phase" => "train",
      "workload" => "campaign_self_play",
      "start_seed" => 100,
      "chunk_size" => 1,
      "chunk_count" => 4,
      "engine_version" => "eng-1",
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
    }

    {:ok, m} = Protocol.sign_admin("manifest", Map.merge(base, overrides), "main", priv, 1_000)
    m
  end

  defp sample_summary do
    %{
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
  end

  test "gradient batches use the same slot, claim renewal and completion path as campaign chunks" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    assert {:ok, :applied} =
             Replica.apply_message(replica, sign_manifest(priv, %{"chunk_count" => 1}))

    {:ok, result} =
      Protocol.wire_message("result", %{
        "manifest_id" => "s1:1",
        "chunk_index" => 0,
        "peer_id" => "peer-a",
        "digest" => String.duplicate("b", 64),
        "summary" => sample_summary()
      })

    assert {:ok, :applied} = Replica.apply_message(replica, result)

    id = String.duplicate("c", 64)
    digest = String.duplicate("d", 64)
    now = 1_000

    {:ok, batch} =
      Protocol.sign_admin(
        "gradient_batch",
        %{
          "id" => id,
          "parent_id" => "s1:1",
          "parent_revision" => 0,
          "input_digest" => digest,
          "ttl_ms" => Protocol.gradient_batch_ms()
        },
        "main",
        priv
      )

    assert {:ok, :applied} = Replica.apply_message(replica, batch, now)
    expires_at = now + batch["ttl_ms"]

    assert [%{manifest: %{"id" => ^id, "expires_at" => ^expires_at}}] =
             Replica.list_active_manifest_summaries(replica, "eng-1")

    assert Replica.manifest_count(replica) == 1
    refute Map.has_key?(Replica.inventory(replica)["manifests"], id)

    test_pid = self()
    :persistent_term.put({TestSlotDriver, :observer}, test_pid)
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)

    {:ok, scheduler} =
      Scheduler.start_link(
        peer_id: "peer-a",
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        clock_fun: fn -> now end,
        broadcast_fun: fn message -> send(test_pid, {:broadcast, message}) end
      )

    Scheduler.mark_model_ready(scheduler, id, now)
    assert_receive {:slot_started, 0, %{manifest_id: ^id, input_digest: ^digest}}
    assert_receive {:broadcast, %{"type" => "claim", "manifest_id" => ^id}}
    assert Scheduler.renew_active_leases(scheduler, now + 1_000) == 1
    assert_receive {:broadcast, %{"type" => "claim", "manifest_id" => ^id}}

    Scheduler.fail_slot(scheduler, 0, id, 0, :worker_crashed)
    assert %{busy_count: 0} = Scheduler.status(scheduler)
    refute Replica.available?(replica, id, 0, now + Protocol.max_lease_ms())
    reclaimed_at = now + 1_000 + Protocol.max_lease_ms()

    {:ok, replacement} =
      Scheduler.start_link(
        peer_id: "peer-b",
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        clock_fun: fn -> reclaimed_at end,
        broadcast_fun: fn message -> send(test_pid, {:broadcast, message}) end
      )

    Scheduler.mark_model_ready(replacement, id, reclaimed_at)
    assert_receive {:slot_started, 0, %{manifest_id: ^id, input_digest: ^digest}}
    assert_receive {:broadcast, %{"type" => "claim", "manifest_id" => ^id, "peer_id" => "peer-b"}}

    assert {:ok, %{broadcasted: false, busy_count: 0}} =
             Scheduler.complete_slot(scheduler, 0, id, 0, String.duplicate("f", 64), %{})

    assert {:ok, %{broadcasted: true, busy_count: 0}} =
             Scheduler.complete_slot(replacement, 0, id, 0, String.duplicate("e", 64), %{})

    assert_receive {:broadcast,
                    %{"type" => "gradient_result", "manifest_id" => ^id, "peer_id" => "peer-b"} =
                      gradient}

    assert {:ok, :ignored} = Replica.apply_message(replica, gradient, reclaimed_at)
    assert Replica.leases(replica, id, reclaimed_at) == []
    refute Replica.available?(replica, id, 0, reclaimed_at)
  end

  test "shares slots fairly across concurrent series and prioritizes eval within a series" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    m_s1_train =
      sign_manifest(priv, %{
        "id" => "s1:1",
        "series_id" => "s1",
        "eval_runs" => 2,
        "eval_start_seed" => 500
      })

    m_s1_eval =
      sign_manifest(priv, %{
        "id" => "s1:1:eval",
        "series_id" => "s1",
        "phase" => "eval",
        "eval_runs" => 2,
        "eval_start_seed" => 500,
        "start_seed" => 500,
        "chunk_count" => 2
      })

    m_s2_train = sign_manifest(priv, %{"id" => "s2:1", "series_id" => "s2"})

    for m <- [m_s1_train, m_s1_eval, m_s2_train] do
      assert {:ok, :applied} = Replica.apply_message(replica, m)
    end

    test_pid = self()
    :persistent_term.put({TestSlotDriver, :observer}, test_pid)
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)

    {:ok, sched} =
      Scheduler.start_link(
        peer_id: "peer-a",
        engine_version: "eng-1",
        slot_count: 2,
        replica: replica,
        driver: TestSlotDriver,
        model_ready: %{"s1:1" => 1_000, "s1:1:eval" => 1_000, "s2:1" => 1_000},
        broadcast_fun: fn msg -> send(test_pid, {:broadcast, msg}) end
      )

    Scheduler.wake(sched)

    assert_receive {:slot_started, 0, %{manifest_id: "s1:1:eval", chunk_index: 0}}
    assert_receive {:slot_started, 1, %{manifest_id: "s2:1", chunk_index: 0}}
  end

  test "renews active slot lease and backs off failed chunks while keeping slots productive" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    m = sign_manifest(priv, %{"id" => "s1:1", "series_id" => "s1", "chunk_count" => 2})
    assert {:ok, :applied} = Replica.apply_message(replica, m)

    test_pid = self()
    :persistent_term.put({TestSlotDriver, :observer}, test_pid)
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)

    {:ok, sched} =
      Scheduler.start_link(
        peer_id: "peer-a",
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        lease_renew_ms: 20,
        chunk_backoff_ms: 60,
        broadcast_fun: fn msg -> send(test_pid, {:broadcast, msg}) end
      )

    Scheduler.mark_model_ready(sched, "s1:1", 1_000)
    assert_receive {:slot_started, 0, %{manifest_id: "s1:1", chunk_index: 0}}
    assert_receive {:broadcast, %{"type" => "claim", "chunk_index" => 0}}
    # Lease renewal fires while slot is busy
    assert_receive {:broadcast, %{"type" => "claim", "chunk_index" => 0}}, 200

    # Fail chunk 0 -> slot moves immediately to chunk 1
    Scheduler.fail_slot(sched, 0, "s1:1", 0, :timeout)
    assert_receive {:slot_started, 0, %{manifest_id: "s1:1", chunk_index: 1}}

    # Complete chunk 1 -> result is recorded and broadcast
    Scheduler.complete_slot(sched, 0, "s1:1", 1, String.duplicate("d", 64), sample_summary())
    assert_receive {:broadcast, %{"type" => "result", "chunk_index" => 1}}
  end

  test "another peer's unclaimed chunks become eligible after the 3s lease grace period" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    assert {:ok, :applied} =
             Replica.apply_message(replica, sign_manifest(priv, %{"chunk_count" => 2}), 1_000)

    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => "s1:1",
        "chunk_index" => 0,
        "peer_id" => "peer-b",
        "ttl_ms" => Protocol.max_lease_ms()
      })

    assert {:ok, :applied} = Replica.apply_message(replica, claim, 1_000)

    clock_key = {__MODULE__, :clock}
    :persistent_term.put(clock_key, 4_000)
    on_exit(fn -> :persistent_term.erase(clock_key) end)
    :persistent_term.put({TestSlotDriver, :observer}, self())
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)

    {:ok, scheduler} =
      Scheduler.start_link(
        peer_id: "peer-a",
        peer_ids: ["peer-b"],
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        clock_fun: fn -> :persistent_term.get(clock_key) end
      )

    Scheduler.mark_model_ready(scheduler, "s1:1", 1_000)
    assert %{busy_count: 0} = Scheduler.status(scheduler)
    refute_receive {:slot_started, _, _}, 0

    :persistent_term.put(clock_key, 4_001)
    Scheduler.wake(scheduler)
    assert_receive {:slot_started, 0, %{manifest_id: "s1:1", chunk_index: 1, preferred: false}}
  end

  test "drains leased chunks without claiming replacements or retrying failed work" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")
    assert {:ok, :applied} = Replica.apply_message(replica, sign_manifest(priv, %{}))

    test_pid = self()
    :persistent_term.put({TestSlotDriver, :observer}, test_pid)
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)

    {:ok, sched} =
      Scheduler.start_link(
        peer_id: "peer-a",
        engine_version: "eng-1",
        slot_count: 2,
        replica: replica,
        driver: TestSlotDriver,
        chunk_backoff_ms: 5,
        broadcast_fun: fn msg -> send(test_pid, {:broadcast, msg}) end
      )

    Scheduler.mark_model_ready(sched, "s1:1", 1_000)
    assert_receive {:slot_started, 0, %{chunk_index: 0}}
    assert_receive {:slot_started, 1, %{chunk_index: 1}}
    assert Scheduler.drain(sched) == %{draining: true, busy_count: 2}
    assert Scheduler.renew_active_leases(sched, System.system_time(:millisecond) + 1_000) == 2

    assert {:ok, %{broadcasted: true, busy_count: 1}} =
             Scheduler.complete_slot(
               sched,
               0,
               "s1:1",
               0,
               String.duplicate("d", 64),
               sample_summary()
             )

    assert_receive {:broadcast, %{"type" => "result", "chunk_index" => 0}}

    assert {:ok, %{broadcasted: false, busy_count: 1}} =
             Scheduler.complete_slot(
               sched,
               0,
               "s1:1",
               0,
               String.duplicate("d", 64),
               sample_summary()
             )

    refute_receive {:broadcast, %{"type" => "result", "chunk_index" => 0}}, 0
    Scheduler.fail_slot(sched, 1, "s1:1", 1, :timeout)
    Scheduler.wake(sched)
    assert %{draining: true, busy_count: 0} = Scheduler.status(sched)
    assert %{wake_timer: nil, chunk_retry_at: %{}} = :sys.get_state(sched)
    refute_receive {:slot_started, _, _}, 25
  end

  test "backed-off chunk leaves slots available for other chunks and becomes eligible at deadline" do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    assert {:ok, :applied} =
             Replica.apply_message(replica, sign_manifest(priv, %{"chunk_count" => 2}), 1_000)

    clock_key = {__MODULE__, :backoff_clock}
    :persistent_term.put(clock_key, 1_000)
    on_exit(fn -> :persistent_term.erase(clock_key) end)
    :persistent_term.put({TestSlotDriver, :observer}, self())
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)

    {:ok, scheduler} =
      Scheduler.start_link(
        peer_id: "peer-a",
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        chunk_backoff_ms: 20_000,
        clock_fun: fn -> :persistent_term.get(clock_key) end
      )

    Scheduler.mark_model_ready(scheduler, "s1:1", 1_000)
    assert_receive {:slot_started, 0, %{manifest_id: "s1:1", chunk_index: 0}}

    Scheduler.fail_slot(scheduler, 0, "s1:1", 0, :timeout)
    assert_receive {:slot_started, 0, %{manifest_id: "s1:1", chunk_index: 1}}

    :persistent_term.put(clock_key, 20_999)

    assert {:ok, %{busy_count: 0}} =
             Scheduler.complete_slot(
               scheduler,
               0,
               "s1:1",
               1,
               String.duplicate("d", 64),
               sample_summary()
             )

    refute_receive {:slot_started, _, _}, 0

    :persistent_term.put(clock_key, 21_000)
    Scheduler.wake(scheduler)
    assert_receive {:slot_started, 0, %{manifest_id: "s1:1", chunk_index: 0}}
  end

  test "scheduler prunes completed manifests from model_ready and expired chunk backoffs" do
    :persistent_term.put({TestSlotDriver, :observer}, self())
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    {:ok, m} =
      Protocol.sign_admin(
        "manifest",
        %{
          "id" => "done:1",
          "series_id" => "done",
          "round" => 1,
          "rounds" => 1,
          "phase" => "train",
          "workload" => "campaign_self_play",
          "start_seed" => 10,
          "chunk_size" => 1,
          "chunk_count" => 1,
          "engine_version" => "eng-1",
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

    assert {:ok, :applied} = Replica.apply_message(replica, m)

    {:ok, sched} =
      Scheduler.start_link(
        peer_id: "peer-1",
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        clock_fun: fn -> 5_000 end
      )

    Scheduler.mark_model_ready(sched, "done:1", 1_000)
    assert_receive {:slot_started, 0, %{manifest_id: "done:1", chunk_index: 0}}

    Scheduler.complete_slot(sched, 0, "done:1", 0, String.duplicate("d", 64), sample_summary())
    _ = Scheduler.status(sched)

    state = :sys.get_state(sched)
    assert state.model_ready == %{}
    assert state.chunk_retry_at == %{}
    assert state.busy_slots == %{}
  end

  test "scheduler retains model_ready across pause and resume" do
    :persistent_term.put({TestSlotDriver, :observer}, self())
    on_exit(fn -> :persistent_term.erase({TestSlotDriver, :observer}) end)
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, auth} = Protocol.pin_authority("main", Base.encode16(pub, case: :lower))
    {:ok, replica} = Replica.start_link(name: nil, authority: auth, engine_version: "eng-1")

    m = sign_manifest(priv, %{"id" => "p1:1", "series_id" => "p1", "chunk_count" => 2})
    assert {:ok, :applied} = Replica.apply_message(replica, m)

    {:ok, pause} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => "p1:1", "status" => "paused", "revision" => 1},
        "main",
        priv
      )

    {:ok, resume} =
      Protocol.sign_admin(
        "lifecycle",
        %{"manifest_id" => "p1:1", "status" => "active", "revision" => 2},
        "main",
        priv
      )

    {:ok, sched} =
      Scheduler.start_link(
        peer_id: "peer-1",
        engine_version: "eng-1",
        slot_count: 1,
        replica: replica,
        driver: TestSlotDriver,
        clock_fun: fn -> 5_000 end
      )

    assert {:ok, :applied} = Replica.apply_message(replica, pause)
    Scheduler.mark_model_ready(sched, "p1:1", 1_000)
    refute_receive {:slot_started, _, _}, 50

    assert {:ok, :applied} = Replica.apply_message(replica, resume)
    Scheduler.wake(sched)
    assert_receive {:slot_started, 0, %{manifest_id: "p1:1", chunk_index: 0}}
  end
end
