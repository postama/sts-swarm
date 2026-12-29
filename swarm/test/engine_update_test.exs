defmodule SpireSwarm.EngineUpdateTest do
  use ExUnit.Case, async: false
  alias SpireSwarm.{EngineUpdate, Session}
  @current String.duplicate("a", 64)
  @deployed String.duplicate("b", 64)
  @other String.duplicate("c", 64)

  defp start_update(opts \\ []) do
    test_pid = self()
    {:ok, session} = Session.start_link(name: nil, auto_tick: true)
    emit = Keyword.get(opts, :emit_fun, fn event -> send(test_pid, {:event, event}) end)

    {:ok, update} =
      EngineUpdate.start_link(
        [name: nil, session: session, control: self(), emit_fun: emit] ++
          Keyword.take(opts, [:flush_retry_ms, :max_flush_retries])
      )

    EngineUpdate.initialize(update, @current, Keyword.get(opts, :auto_reload, true))
    {update, session}
  end

  test "initialize leaves session auto_tick under session ownership" do
    {update, session} = start_update(auto_reload: false)
    assert Session.state_snapshot(session)["auto_tick"] == true
    GenServer.stop(update)
    GenServer.stop(session)
  end

  defp fetch_event do
    assert_receive {:event, %{"event" => "engine_update_fetch", "token" => token}}, 500
    token
  end

  test "coalesces concurrent triggers and ignores stale check results" do
    {update, session} = start_update()
    EngineUpdate.notice(update, "d" <> String.duplicate("d", 63))
    token = fetch_event()
    EngineUpdate.notice(update, @deployed)
    EngineUpdate.fetch_result(update, token + 1, @deployed)
    refute_receive {:event, %{"event" => "engine_update_drain"}}, 30
    EngineUpdate.fetch_result(update, token, @current)
    assert_receive {:event, %{"event" => "engine_update_fetch", "token" => next}}, 500
    EngineUpdate.fetch_result(update, next, @deployed)
    assert_receive {:event, %{"event" => "engine_update_state", "status" => "draining"}}, 500
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    assert_receive {:"$gen_cast", {:engine_update_target, @deployed}}, 500
    assert %{"auto_tick" => false} = Session.state_snapshot(session)
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "headless update waits for drain and flush idle verification" do
    {update, session} = start_update(auto_reload: false)
    EngineUpdate.reconnect(update)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    refute_receive {:event, %{"event" => "engine_update_flush"}}, 30
    EngineUpdate.idle(update, true, false)
    EngineUpdate.drain_ready(update)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_result(update, true, false)

    assert_receive {:event, %{"event" => "engine_update_state", "status" => "update_available"}},
                   500

    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "auto reload transitions through storage success or blocks on storage failure" do
    for outcome <- [true, false] do
      {update, session} = start_update()
      EngineUpdate.notice(update, @deployed)
      token = fetch_event()
      EngineUpdate.fetch_result(update, token, @deployed)
      assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
      EngineUpdate.drain_ready(update)
      EngineUpdate.idle(update, true, false)
      assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
      EngineUpdate.flush_result(update, true, false)
      assert_receive {:event, %{"event" => "engine_update_persist"}}, 500
      EngineUpdate.storage_result(update, outcome)
      phase = if outcome, do: "reloading", else: "reload_blocked"
      assert_receive {:event, %{"event" => "engine_update_state", "status" => ^phase}}, 500
      if outcome, do: assert_receive({:event, %{"event" => "engine_update_reload"}}, 500)
      GenServer.stop(update)
      GenServer.stop(session)
    end
  end

  test "unchanged notices deduplicate while reconnect bypasses them and failed reads remain retryable" do
    {update, session} = start_update(auto_reload: false)
    EngineUpdate.notice(update, @deployed)
    first = fetch_event()
    EngineUpdate.fetch_result(update, first, @current)
    EngineUpdate.notice(update, @deployed)
    refute_receive {:event, %{"event" => "engine_update_fetch"}}, 30

    EngineUpdate.reconnect(update)
    second = fetch_event()
    EngineUpdate.fetch_result(update, second, nil)
    EngineUpdate.notice(update, @other)
    third = fetch_event()
    EngineUpdate.fetch_result(update, third, "not-a-version")
    EngineUpdate.notice(update, @other)
    fourth = fetch_event()
    EngineUpdate.fetch_result(update, fourth, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "idle verification after flush retries when work resumed or flush failed" do
    {update, session} = start_update()
    EngineUpdate.notice(update, @deployed)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    EngineUpdate.drain_ready(update)
    EngineUpdate.idle(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_result(update, false, false)
    EngineUpdate.idle(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_result(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_persist"}}, 500
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "flush failure on an idle host retries and a successful retry proceeds" do
    {update, session} = start_update(flush_retry_ms: 5, max_flush_retries: 2)
    EngineUpdate.notice(update, @deployed)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    EngineUpdate.drain_ready(update)
    EngineUpdate.idle(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_failed(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_result(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_persist"}}, 500
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "flush failure exhausts bounded retries and explicitly blocks reload" do
    {update, session} = start_update(flush_retry_ms: 5, max_flush_retries: 1)
    EngineUpdate.notice(update, @deployed)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    EngineUpdate.drain_ready(update)
    EngineUpdate.idle(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_failed(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_failed(update, true, false)

    assert_receive {:event, %{"event" => "engine_update_state", "status" => "reload_blocked"}},
                   500

    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "version with trailing newline is rejected as malformed" do
    {update, session} = start_update(auto_reload: false)
    EngineUpdate.notice(update, @deployed)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed <> "\n")
    EngineUpdate.notice(update, @deployed)
    assert_receive {:event, %{"event" => "engine_update_fetch", "token" => next}}, 500
    EngineUpdate.fetch_result(update, next, @current)
    refute_receive {:event, %{"event" => "engine_update_drain"}}, 30
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "a notice queued during an unchanged check stays retryable after the follow-up fails" do
    {update, session} = start_update(auto_reload: false)
    EngineUpdate.notice(update, @other)
    first = fetch_event()
    EngineUpdate.notice(update, @deployed)
    EngineUpdate.fetch_result(update, first, @current)
    second = fetch_event()
    EngineUpdate.fetch_result(update, second, nil)

    EngineUpdate.notice(update, @deployed)
    retry = fetch_event()
    EngineUpdate.fetch_result(update, retry, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "repeated attempts block before session storage writes are requested" do
    {update, session} = start_update()
    EngineUpdate.notice(update, @deployed)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    EngineUpdate.drain_ready(update)
    EngineUpdate.idle(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.flush_result(update, true, false, %{"from" => @current, "to" => @deployed})

    assert_receive {:event, %{"event" => "engine_update_state", "status" => "reload_blocked"}},
                   500

    refute_receive {:event, %{"event" => "engine_update_persist"}}, 30
    GenServer.stop(update)
    GenServer.stop(session)
  end

  test "flush and persistence phases ignore duplicate idle and result messages" do
    {update, session} = start_update()
    EngineUpdate.notice(update, @deployed)
    token = fetch_event()
    EngineUpdate.fetch_result(update, token, @deployed)
    assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
    EngineUpdate.drain_ready(update)
    EngineUpdate.idle(update, true, false)
    assert_receive {:event, %{"event" => "engine_update_flush"}}, 500
    EngineUpdate.idle(update, true, false)
    EngineUpdate.flush_result(update, true, false, nil)
    assert_receive {:event, %{"event" => "engine_update_persist"}}, 500
    EngineUpdate.idle(update, true, false)
    EngineUpdate.flush_result(update, true, false, nil)
    refute_receive {:event, %{"event" => "engine_update_persist"}}, 30
    EngineUpdate.storage_result(update, true)
    assert_receive {:event, %{"event" => "engine_update_reload"}}, 500
    EngineUpdate.storage_result(update, true)
    refute_receive {:event, %{"event" => "engine_update_reload"}}, 30
    GenServer.stop(update)
    GenServer.stop(session)
  end

  for trigger <- [:notice, :reconnect, :mismatch] do
    test "a #{trigger} during an in-flight metadata read queues a fresh check" do
      {update, session} = start_update(auto_reload: false)
      EngineUpdate.notice(update, @other)
      stale = fetch_event()

      case unquote(trigger) do
        :notice -> EngineUpdate.notice(update, @deployed)
        :reconnect -> EngineUpdate.reconnect(update)
        :mismatch -> EngineUpdate.mismatch(update)
      end

      EngineUpdate.fetch_result(update, stale, @current)
      fresh = fetch_event()
      EngineUpdate.fetch_result(update, fresh, @deployed)
      assert_receive {:event, %{"event" => "engine_update_drain"}}, 500
      GenServer.stop(update)
      GenServer.stop(session)
    end
  end
end
