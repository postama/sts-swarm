defmodule SpireSwarm.RoundWatchTest.Source do
  use GenServer
  def start_link, do: GenServer.start_link(__MODULE__, %{entries: []})
  def set(pid, entries), do: GenServer.call(pid, {:set, entries})
  def init(state), do: {:ok, state}
  def handle_call({:set, entries}, _from, state), do: {:reply, :ok, %{state | entries: entries}}
  def handle_call(:list_manifest_summaries, _from, state), do: {:reply, state.entries, state}
end

defmodule SpireSwarm.RoundWatchTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.RoundWatch
  alias SpireSwarm.RoundWatch.Transition
  alias SpireSwarm.RoundWatchTest.Source
  alias SpireSwarm.{Protocol, Replica, Session}

  defp entry(overrides \\ %{}) do
    Map.merge(
      %{
        manifest: %{
          "id" => "m-train",
          "series_id" => "s",
          "round" => 1,
          "phase" => "train",
          "chunk_count" => 2,
          "eval_runs" => 0,
          "created_at" => 1_000
        },
        lifecycle: %{"status" => "active", "revision" => 1},
        training: nil,
        result_count: 0,
        reissue_chunks: []
      },
      overrides
    )
  end

  defp transition(w, action, now), do: Transition.apply(w, action, now) |> elem(0)

  test "progress projection covers missing through completed and keeps the exact string-key shape" do
    {:ok, source} = Source.start_link()
    {:ok, server} = RoundWatch.start_link(name: nil, replica: source)

    missing = RoundWatch.progress(server, "s", 1)
    assert missing["train"]["status"] == "missing"
    assert missing["reason"] == "Series 's' has not been observed in the replica yet."

    assert Map.keys(missing["train"]) |> Enum.sort() ==
             [
               "createdAt",
               "chunksExpected",
               "chunksObserved",
               "lifecycleRevision",
               "lifecycleStatus",
               "manifestId",
               "present",
               "reissueChunks",
               "status",
               "trainingCompletedAt",
               "trainingReportPresent"
             ]
             |> Enum.sort()

    assert Map.keys(missing["evaluation"]) |> Enum.all?(&is_binary/1)
    assert %{"error" => "invalid_params"} = RoundWatch.progress(server, "  ", 1)

    pending = entry()
    :ok = Source.set(source, [pending])
    report = RoundWatch.progress(server, "s", 1)
    assert report["train"]["status"] == "pending"
    assert report["reason"] == "Round 1 training in progress (0/2 chunks)."

    :ok = Source.set(source, [entry(%{result_count: 1})])
    assert RoundWatch.progress(server, "s", 1)["train"]["status"] == "in_progress"

    :ok = Source.set(source, [entry(%{result_count: 2, reissue_chunks: [1]})])
    assert RoundWatch.progress(server, "s", 1)["train"]["status"] == "reissuing"

    :ok = Source.set(source, [entry(%{result_count: 2})])
    assert RoundWatch.progress(server, "s", 1)["train"]["status"] == "awaiting_training_report"

    :ok = Source.set(source, [entry(%{result_count: 2, training: %{"completed_at" => 1_500}})])
    no_eval = RoundWatch.progress(server, "s", 1)
    assert no_eval["evaluation"]["status"] == "not_scheduled"
    assert no_eval["evaluation"]["chunksExpected"] == 0
    assert no_eval["complete"]

    assert no_eval["reason"] ==
             "Round 1 completed (training reported; development evaluation disabled)."

    :ok = Source.set(source, [entry()])
    RoundWatch.paused_series(server, ["s"])
    paused = RoundWatch.progress(server, "s", 1)
    assert paused["seriesPaused"]
    assert paused["paused"]
    assert paused["reason"] == "Series 's' is paused."

    RoundWatch.paused_series(server, [])

    trained_eval =
      entry(%{
        manifest: Map.put(entry().manifest, "eval_runs", 1),
        result_count: 2,
        training: %{"completed_at" => 1_500}
      })

    :ok = Source.set(source, [trained_eval])
    waiting_eval = RoundWatch.progress(server, "s", 1)
    assert waiting_eval["evaluation"]["status"] == "pending"
    assert waiting_eval["evaluation"]["chunksExpected"] == 1
    assert waiting_eval["reason"] == "Round 1 trained; awaiting development evaluation manifest."

    :ok = Source.set(source, [entry(%{lifecycle: %{"status" => "canceled", "revision" => 2}})])
    canceled = RoundWatch.progress(server, "s", 1)
    assert canceled["canceled"]
    assert canceled["reason"] == "Round 1 was canceled."

    :ok = Source.set(source, [entry(%{result_count: 2, training: %{"completed_at" => 1_500}})])
    assert RoundWatch.progress(server, "s", 1)["complete"]
  end

  test "durable transition suppresses all terminal observations while disconnected and resumes fresh" do
    original = %{
      "id" => "d",
      "kind" => "durable",
      "status" => "active",
      "deadlineAt" => 100,
      "lastObservation" => %{"progressKey" => "a"},
      "lastObservationAt" => 5,
      "lastObservationConnectivity" => "synced",
      "lastProgressKey" => "a",
      "lastProgressAt" => 1,
      "lastConnectedProgressAt" => 1
    }

    for progress <- [%{"complete" => true}, %{"paused" => true}, %{"canceled" => true}] do
      result = transition(original, {:observe, progress, "closed"}, 10)
      assert result["status"] == "active"
      assert result["lastObservation"] == original["lastObservation"]
      assert result["lastObservationAt"] == 5
      assert result["lastObservationConnectivity"] == "synced"
      assert result["lastConnectedProgressAt"] == nil
      assert result["interveningDisconnect"]
      assert result["lastDisconnectAt"] == 10
      assert result["deadlineAt"] == 100
    end

    disconnected = transition(original, {:observe, %{"progressKey" => "b"}, "closed"}, 10)
    assert transition(disconnected, :stall_timeout, 50)["status"] == "active"
    expired = transition(%{disconnected | "deadlineAt" => 50}, :deadline, 50)
    assert expired["status"] == "timed_out"
    assert expired["reason"] == "Watch deadline expired while disconnected."
    assert expired["lastObservationAt"] == 5
    assert expired["lastObservationConnectivity"] == "synced"
    offline_terminal = transition(original, {:observe, %{"paused" => true}, "closed"}, 15)
    assert offline_terminal["lastObservationAt"] == 5
    assert offline_terminal["lastObservationConnectivity"] == "synced"
    reconnected = transition(disconnected, {:observe, %{"progressKey" => "b"}, "connected"}, 20)
    assert reconnected["status"] == "active"
    assert reconnected["lastConnectedProgressAt"] == 20
    assert reconnected["lastProgressAt"] == 20
  end

  test "shared transition handles deadlines, cancel, stall, offline completion and hard disconnect" do
    base = %{
      "id" => "w",
      "kind" => "durable",
      "status" => "active",
      "deadlineAt" => 10,
      "connectivity" => "relay_only",
      "stallMs" => 5,
      "timeoutMs" => 20
    }

    assert transition(base, {:observe, %{"complete" => true}, "relay_only"}, 10)["status"] ==
             "timed_out"

    canceled = transition(%{base | "deadlineAt" => 20}, {:cancel, "operator"}, 5)
    assert canceled["status"] == "watch_canceled"
    assert is_nil(canceled["eventKind"])

    assert transition(
             Map.merge(base, %{"deadlineAt" => 20, "lastConnectedProgressAt" => 1}),
             :stall_timeout,
             8
           )["status"] == "stalled"

    interactive = %{base | "kind" => "interactive", "deadlineAt" => 20}

    offline =
      transition(interactive, {:observe, %{"complete" => true, "reason" => "done"}, "closed"}, 5)

    assert offline["status"] == "completed"
    assert offline["cachedOffline"] and offline["offlineLabel"] == "cached_offline"
    assert transition(interactive, {:observe, %{}, "connecting"}, 5)["status"] == "active"
    hard = transition(interactive, {:observe, %{}, "closed"}, 5)
    assert hard["errorCode"] == "DISCONNECTED"
    assert hard["remainingTimeoutMs"] == 15
    assert hard["status"] == "disconnected"
  end

  test "active watch hydration preserves deadline and observation while resetting connected stall clock" do
    {:ok, source} = Source.start_link()
    {:ok, server} = RoundWatch.start_link(name: nil, replica: source)
    prior = %{"progressKey" => "persisted", "complete" => false}
    deadline = System.system_time(:millisecond) + 10_000

    assert %{"settled" => false, "watch" => watch} =
             RoundWatch.start_watch(server, %{
               "id" => "restored",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 20_000,
               "deadlineAt" => deadline,
               "lastObservation" => prior,
               "lastProgressKey" => "persisted",
               "lastProgressAt" => 12
             })

    assert watch["deadlineAt"] == deadline
    assert watch["lastObservation"] == prior
    assert watch["lastProgressAt"] == 12
    assert watch["lastConnectedProgressAt"] == nil
    assert watch["interveningDisconnect"]
  end

  test "stall timer resets on progress and ignores stale timer tokens" do
    {:ok, source} = Source.start_link()
    test_pid = self()

    {:ok, server} =
      RoundWatch.start_link(
        name: nil,
        replica: source,
        emit_fun: fn e -> send(test_pid, {:event, e}) end
      )

    RoundWatch.connectivity(server, "connected")

    assert %{"watch" => _w} =
             RoundWatch.start_watch(server, %{
               "id" => "reset",
               "kind" => "interactive",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 500,
               "stallMs" => 120
             })

    refute_receive {:event, _}, 10
    send(server, {:watch_timer, "reset", :stall, make_ref()})
    :ok = Source.set(source, [entry(%{result_count: 1})])
    RoundWatch.replica_changed(server)
    assert_receive {:event, %{"watch" => %{"lastProgressKey" => key}}} when is_binary(key)
    refute_receive {:event, %{"watch" => %{"status" => "stalled"}}, _}, 70
    assert_receive {:event, %{"settled" => true, "watch" => %{"status" => "stalled"}}}, 150

    assert %{"settled" => false, "watch" => %{"status" => "active", "kind" => "interactive"}} =
             RoundWatch.start_watch(server, %{
               "id" => "reset",
               "kind" => "interactive",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 500,
               "stallMs" => 0
             })

    assert %{"settled" => false, "watch" => %{"status" => "active"}} =
             RoundWatch.start_watch(server, %{
               "id" => "durable-reset",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 500,
               "stallMs" => 120
             })

    Process.sleep(140)

    assert %{"settled" => true, "watch" => %{"status" => "stalled"}} =
             RoundWatch.start_watch(server, %{
               "id" => "durable-reset",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1
             })

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "zero",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 200,
               "stallMs" => 0
             })

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "large",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 100,
               "stallMs" => 100
             })
  end

  test "real deadline timer wins over late completion and preserves last observation" do
    {:ok, source} = Source.start_link()
    :ok = Source.set(source, [entry()])
    test_pid = self()

    {:ok, server} =
      RoundWatch.start_link(
        name: nil,
        replica: source,
        emit_fun: fn e -> send(test_pid, {:event, e}) end
      )

    RoundWatch.connectivity(server, "connected")

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "deadline",
               "seriesId" => "s",
               "round" => 1,
               "kind" => "durable",
               "timeoutMs" => 50,
               "deadlineAt" => System.system_time(:millisecond) + 50
             })

    :ok = Source.set(source, [entry(%{result_count: 2, training: %{"completed_at" => 2_000}})])
    Process.sleep(75)
    RoundWatch.replica_changed(server)

    watch = RoundWatch.cancel(server, "deadline")["watch"]

    assert watch["status"] == "timed_out"
    assert watch["lastObservation"]["train"]["chunksObserved"] == 0
    assert watch["reason"] =~ "expired"
  end

  test "stall detection is suppressed for zero and timeout-sized windows" do
    {:ok, source} = Source.start_link()
    test_pid = self()

    {:ok, server} =
      RoundWatch.start_link(
        name: nil,
        replica: source,
        emit_fun: fn event -> send(test_pid, {:event, event}) end
      )

    RoundWatch.connectivity(server, "connected")

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "no-stall",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 500,
               "stallMs" => 0
             })

    Process.sleep(60)
    assert %{"watch" => %{"status" => "watch_canceled"}} = RoundWatch.cancel(server, "no-stall")

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "equal-window",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 60,
               "stallMs" => 60
             })

    Process.sleep(90)
    assert %{"watch" => %{"status" => "timed_out"}} = RoundWatch.cancel(server, "equal-window")
  end

  test "cancel emits only when the deadline wins the transition" do
    {:ok, source} = Source.start_link()
    test_pid = self()
    {:ok, clock} = Agent.start_link(fn -> 1_000 end)

    {:ok, server} =
      RoundWatch.start_link(
        name: nil,
        replica: source,
        clock_fun: fn -> Agent.get(clock, & &1) end,
        emit_fun: fn event -> send(test_pid, {:event, event}) end
      )

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "normal-cancel",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 10_000,
               "deadlineAt" => 11_000
             })

    assert %{"watch" => %{"status" => "watch_canceled"}} =
             RoundWatch.cancel(server, "normal-cancel")

    refute_receive {:event, _}

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "deadline-cancel",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 10_000,
               "deadlineAt" => 11_000
             })

    Agent.update(clock, fn _ -> 11_000 end)
    assert %{"watch" => %{"status" => "timed_out"}} = RoundWatch.cancel(server, "deadline-cancel")

    assert_receive {:event,
                    %{"event" => "round_watch_event", "watch" => %{"status" => "timed_out"}}}
  end

  test "settled durable watches leave reevaluation and recent settled IDs are bounded" do
    {:ok, source} = Source.start_link()
    test_pid = self()

    {:ok, server} =
      RoundWatch.start_link(
        name: nil,
        replica: source,
        emit_fun: fn event -> send(test_pid, {:event, event}) end
      )

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "settled-0",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 10_000
             })

    assert %{"watch" => %{"status" => "watch_canceled"}} =
             RoundWatch.cancel(server, "settled-0")

    refute_receive {:event, _}
    :ok = Source.set(source, [entry(%{result_count: 2, training: %{"completed_at" => 2_000}})])
    RoundWatch.replica_changed(server)
    refute_receive {:event, _}

    for index <- 1..64 do
      id = "settled-#{index}"

      assert %{"settled" => false} =
               RoundWatch.start_watch(server, %{
                 "id" => id,
                 "kind" => "durable",
                 "seriesId" => "s",
                 "round" => 1,
                 "timeoutMs" => 10_000
               })

      assert %{"watch" => %{"status" => "watch_canceled"}} = RoundWatch.cancel(server, id)
    end

    assert %{"settled" => false, "watch" => %{"status" => "active"}} =
             RoundWatch.start_watch(server, %{
               "id" => "settled-0",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 10_000
             })
  end

  test "session pause, connectivity, and replica changes update watches without polling" do
    test_pid = self()

    {:ok, replica} =
      Replica.start_link(
        name: nil,
        emit: fn event ->
          if event["event"] == "replica_changes",
            do: RoundWatch.replica_changed(:spire_swarm_test_round_watch)

          send(test_pid, {:replica_event, event})
        end
      )

    {:ok, server} =
      RoundWatch.start_link(
        name: :spire_swarm_test_round_watch,
        replica: replica,
        emit_fun: fn event -> send(test_pid, {:event, event}) end
      )

    {:ok, session} =
      Session.start_link(name: nil, replica: replica, round_watch: :spire_swarm_test_round_watch)

    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    {:ok, authority} = Protocol.pin_authority("round-watch", Base.encode16(pub, case: :lower))
    assert :ok = Replica.configure(replica, authority, "engine")

    assert %{"settled" => false} =
             RoundWatch.start_watch(server, %{
               "id" => "event-driven",
               "kind" => "durable",
               "seriesId" => "s",
               "round" => 1,
               "timeoutMs" => 10_000
             })

    RoundWatch.connectivity(server, "connected")
    assert_receive {:event, %{"watch" => %{"connectivity" => "connected"}}}

    {:ok, manifest} =
      Protocol.sign_admin(
        "manifest",
        %{
          "id" => "s:1",
          "series_id" => "s",
          "round" => 1,
          "rounds" => 1,
          "phase" => "train",
          "workload" => "campaign_self_play",
          "start_seed" => 10,
          "chunk_size" => 1,
          "chunk_count" => 2,
          "engine_version" => "engine",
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
        "round-watch",
        priv,
        1_000
      )

    assert {:ok, :applied} = Replica.apply_message(replica, manifest, 1_000)
    assert_receive {:replica_event, %{"event" => "replica_changes"}}
    assert_receive {:event, %{"watch" => %{"progress" => %{"train" => %{"present" => true}}}}}
    assert %{"ok" => true} = Session.set_paused_series(session, ["s"])
    assert_receive {:event, %{"settled" => true, "watch" => %{"status" => "paused"}}}

    GenServer.stop(session)
    GenServer.stop(server)
    GenServer.stop(replica)
  end
end
