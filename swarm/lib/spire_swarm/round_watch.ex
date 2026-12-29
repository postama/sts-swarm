defmodule SpireSwarm.RoundWatch do
  @moduledoc "Authoritative round progress projection and event driven watch state."
  use GenServer

  alias SpireSwarm.{Replica, Transport}

  @name :spire_swarm_round_watch

  def start_link(opts \\ []) do
    {name, opts} = Keyword.pop(opts, :name, @name)

    if name,
      do: GenServer.start_link(__MODULE__, opts, name: name),
      else: GenServer.start_link(__MODULE__, opts)
  end

  def progress(server \\ @name, series_id, round),
    do: GenServer.call(server, {:progress, series_id, round})

  def start_watch(server \\ @name, opts), do: GenServer.call(server, {:start_watch, opts})

  def cancel(server \\ @name, id, reason \\ "canceled"),
    do: GenServer.call(server, {:transition, id, {:cancel, reason}})

  def replica_changed(server \\ @name), do: GenServer.cast(server, :reevaluate)
  def paused_series(server \\ @name, ids), do: GenServer.cast(server, {:paused_series, ids})
  def connectivity(server \\ @name, value), do: GenServer.cast(server, {:connectivity, value})

  @impl true
  def init(opts) do
    {:ok,
     %{
       replica: Keyword.get(opts, :replica, :spire_swarm_replica),
       paused_series: MapSet.new(),
       emit: Keyword.get(opts, :emit_fun, &Transport.send_event/1),
       clock: Keyword.get(opts, :clock_fun, fn -> System.system_time(:millisecond) end),
       watches: %{},
       settled_watches: %{},
       settled_order: [],
       connectivity: "connecting"
     }}
  end

  @impl true
  def handle_call({:progress, id, round}, _from, s), do: {:reply, project(s, id, round), s}

  def handle_call({:start_watch, opts}, _from, s) when is_map(opts) do
    id = opts["id"] || opts[:id] || Integer.to_string(System.unique_integer([:positive]))
    old = Map.get(s.watches, id) || Map.get(s.settled_watches, id, %{})

    if terminal?(old) do
      {:reply, %{"ok" => true, "settled" => true, "watch" => public_watch(old)}, s}
    else
      start_watch(s, opts, id, old)
    end
  end

  def handle_call({:transition, id, input}, _from, s) do
    case Map.get(s.watches, id) || Map.get(s.settled_watches, id) do
      nil ->
        {:reply, %{"ok" => true}, s}

      w when is_map(w) ->
        previous_status = w["status"]
        {w, s} = apply_transition(w, input, s, s.clock.(), false)

        if w["status"] != previous_status and w["status"] != "watch_canceled",
          do: emit(s, w, terminal?(w))

        {:reply, %{"ok" => true, "watch" => public_watch(w)}, put_watch(s, w)}
    end
  end

  defp start_watch(s, opts, id, old) do
    now = s.clock.()
    old = if old == %{}, do: old, else: cancel_timers(old)

    last_observation =
      Map.get(old, "lastObservation", opts["lastObservation"] || opts["lastTimelyObservation"])

    watch =
      Map.merge(old, opts)
      |> Map.merge(%{
        "id" => id,
        "kind" => value(opts, "kind", "durable"),
        "status" => "active",
        "startedAt" => Map.get(old, "startedAt", value(opts, "startedAt", now)),
        "deadlineAt" =>
          Map.get(
            old,
            "deadlineAt",
            value(opts, "deadlineAt", now + value(opts, "timeoutMs", 60_000))
          ),
        "lastObservation" => last_observation,
        "lastObservationAt" =>
          Map.get(old, "lastObservationAt", value(opts, "lastObservationAt", nil)),
        "lastObservationConnectivity" =>
          Map.get(
            old,
            "lastObservationConnectivity",
            value(opts, "lastObservationConnectivity", nil)
          ),
        "lastProgressKey" =>
          Map.get(
            old,
            "lastProgressKey",
            value(
              opts,
              "lastProgressKey",
              if(last_observation, do: last_observation["progressKey"])
            )
          ),
        "lastProgressAt" => Map.get(old, "lastProgressAt", value(opts, "lastProgressAt", nil)),
        "lastConnectedProgressAt" => nil,
        "interveningDisconnect" =>
          Map.get(
            old,
            "interveningDisconnect",
            value(opts, "interveningDisconnect", not is_nil(last_observation))
          ),
        "deadlineTimer" => nil,
        "deadlineToken" => nil,
        "stallTimer" => nil,
        "stallToken" => nil
      })

    {watch, s} = observe(watch, s, now)
    {watch, s} = if terminal?(watch), do: {watch, s}, else: arm_deadline(watch, s, now)

    {:reply, %{"ok" => true, "settled" => terminal?(watch), "watch" => public_watch(watch)},
     put_watch(s, watch)}
  end

  @impl true
  def handle_cast(:reevaluate, s), do: {:noreply, reevaluate(s)}

  def handle_cast({:paused_series, ids}, s),
    do: {:noreply, reevaluate(%{s | paused_series: MapSet.new(ids)})}

  def handle_cast({:connectivity, value}, s),
    do: {:noreply, reevaluate(%{s | connectivity: value})}

  @impl true
  def handle_info({:watch_timer, id, kind, token}, s)
      when kind in [:deadline, :stall] and is_reference(token) do
    case Map.get(s.watches, id) do
      nil ->
        {:noreply, s}

      w ->
        token_key = timer_key(kind, :token)

        if terminal?(w) or w[token_key] != token do
          {:noreply, s}
        else
          action = if kind == :deadline, do: :deadline, else: :stall_timeout
          {w, s} = apply_transition(w, action, s, s.clock.(), true)
          {:noreply, put_watch(s, w)}
        end
    end
  end

  def handle_info({:watch_timer, _id, _kind, _token}, s), do: {:noreply, s}

  defp project(s, id, round) when is_binary(id) and is_integer(round) and round > 0 do
    if String.trim(id) == "",
      do: %{"error" => "invalid_params"},
      else: project_valid(s, id, round)
  end

  defp project(_, _, _), do: %{"error" => "invalid_params"}

  defp project_valid(s, id, round) do
    entries =
      Replica.list_manifest_summaries(s.replica)
      |> Enum.filter(&(&1.manifest["series_id"] == id and &1.manifest["eval_panel"] != "final"))

    train =
      Enum.find(entries, &(&1.manifest["round"] == round and &1.manifest["phase"] == "train"))

    eval = Enum.find(entries, &(&1.manifest["round"] == round and &1.manifest["phase"] == "eval"))

    series_paused =
      MapSet.member?(s.paused_series, id) or
        Enum.any?(entries, &(&1.lifecycle["status"] == "paused"))

    t = entry_progress(train, true)
    e = entry_progress(eval, false)

    scheduled =
      if train, do: (train.manifest["eval_runs"] || 0) > 0, else: if(eval, do: true, else: nil)

    e = if eval == nil and train, do: %{e | expected: train.manifest["eval_runs"]}, else: e
    e = if scheduled == false, do: %{e | status: "not_scheduled"}, else: e

    complete = t.status == "complete" and (scheduled == false or e.status == "complete")

    canceled =
      not complete and (t.status == "canceled" or (scheduled == true and e.status == "canceled"))

    paused =
      not complete and not canceled and
        (series_paused or t.status == "paused" or e.status == "paused")

    reason =
      progress_reason(
        id,
        round,
        entries,
        train,
        eval,
        t,
        e,
        scheduled,
        complete,
        canceled,
        paused
      )

    activity =
      [
        get_in(train || %{}, [:manifest, "created_at"]),
        get_in(train || %{}, [:training, "completed_at"]),
        get_in(eval || %{}, [:manifest, "created_at"])
      ]
      |> Enum.filter(&is_integer/1)
      |> Enum.max(fn -> nil end)

    progress_key =
      [
        !!train,
        t.observed,
        t.reissues,
        t.report,
        t.lifecycle || :null,
        t.revision || :null,
        !!eval,
        e.observed,
        e.reissues,
        e.lifecycle || :null,
        e.revision || :null
      ]
      |> :json.encode()
      |> IO.iodata_to_binary()

    %{
      "seriesId" => id,
      "round" => round,
      "seriesFound" => entries != [],
      "seriesPaused" => series_paused,
      "complete" => complete,
      "paused" => paused,
      "canceled" => canceled,
      "reason" => reason,
      "lastActivityAt" => activity,
      "progressKey" => progress_key,
      "manifestIds" => %{"train" => t.id, "eval" => e.id},
      "train" => %{
        "present" => t.present,
        "manifestId" => t.id,
        "status" => t.status,
        "chunksObserved" => t.observed,
        "chunksExpected" => t.expected,
        "reissueChunks" => t.reissues,
        "trainingReportPresent" => t.report,
        "trainingCompletedAt" => t.completed_at,
        "lifecycleStatus" => t.lifecycle,
        "lifecycleRevision" => t.revision,
        "createdAt" => t.created_at
      },
      "evaluation" => %{
        "scheduled" => scheduled,
        "present" => e.present,
        "manifestId" => e.id,
        "status" => e.status,
        "chunksObserved" => e.observed,
        "chunksExpected" => e.expected,
        "reissueChunks" => e.reissues,
        "lifecycleStatus" => e.lifecycle,
        "lifecycleRevision" => e.revision,
        "createdAt" => e.created_at
      }
    }
  end

  defp progress_reason(
         id,
         round,
         entries,
         train,
         _eval,
         t,
         e,
         scheduled,
         complete,
         canceled,
         paused
       ) do
    cond do
      complete and scheduled == false ->
        "Round #{round} completed (training reported; development evaluation disabled)."

      complete ->
        "Round #{round} completed (training and development evaluation finished)."

      canceled ->
        "Round #{round} was canceled."

      paused ->
        "Series '#{id}' is paused."

      train == nil and entries == [] ->
        "Series '#{id}' has not been observed in the replica yet."

      train == nil ->
        "Waiting for round #{round} training manifest to be published."

      t.reissues != [] ->
        "Round #{round} training has pending chunk reissues (#{Enum.join(t.reissues, ", ")})."

      t.status == "awaiting_training_report" ->
        "Round #{round} training chunks complete (#{t.observed}/#{t.expected}); awaiting signed training report."

      t.status != "complete" ->
        "Round #{round} training in progress (#{t.observed}/#{t.expected} chunks)."

      scheduled and e.status == "pending" and not e.present ->
        "Round #{round} trained; awaiting development evaluation manifest."

      e.reissues != [] ->
        "Round #{round} evaluation has pending chunk reissues (#{Enum.join(e.reissues, ", ")})."

      true ->
        "Round #{round} development evaluation in progress (#{e.observed}/#{e.expected} chunks)."
    end
  end

  defp entry_progress(nil, train?),
    do: %{
      present: false,
      id: nil,
      status: if(train?, do: "missing", else: "pending"),
      observed: 0,
      expected: nil,
      reissues: [],
      report: false,
      lifecycle: nil,
      revision: nil,
      completed_at: nil,
      created_at: nil
    }

  defp entry_progress(e, train?) do
    m = e.manifest
    lifecycle = e.lifecycle || %{}
    expected = if train?, do: m["chunk_count"], else: m["chunk_count"] || m["eval_runs"]
    reissues = Map.get(e, :reissue_chunks, []) |> Enum.sort()
    observed = e.result_count
    report = e.training != nil

    chunks_done =
      is_integer(expected) and expected > 0 and observed >= expected and reissues == []

    complete = chunks_done and (not train? or report) and lifecycle["status"] != "canceled"

    status =
      cond do
        lifecycle["status"] == "canceled" -> "canceled"
        complete -> "complete"
        lifecycle["status"] == "paused" -> "paused"
        reissues != [] -> "reissuing"
        train? and chunks_done -> "awaiting_training_report"
        observed > 0 -> "in_progress"
        true -> "pending"
      end

    %{
      present: true,
      id: m["id"],
      status: status,
      observed: observed,
      expected: expected,
      reissues: reissues,
      report: report,
      lifecycle: lifecycle["status"],
      revision: lifecycle["revision"],
      completed_at: get_in(e, [:training, "completed_at"]),
      created_at: m["created_at"]
    }
  end

  defp observe(w, s, now) do
    p = project(s, w["seriesId"], w["round"])

    {next, changed?} =
      SpireSwarm.RoundWatch.Transition.apply(w, {:observe, p, s.connectivity}, now)

    next = if terminal?(next), do: cancel_timers(next), else: next
    {next, s} = if terminal?(next), do: {next, s}, else: arm_watch(next, s, now, changed?)
    {next, s}
  end

  defp reevaluate(s) do
    Enum.reduce(Map.keys(s.watches), s, fn id, acc ->
      case Map.get(acc.watches, id) do
        nil ->
          acc

        w ->
          if terminal?(w) do
            acc
          else
            old_key = w["lastProgressKey"]
            old_status = w["status"]
            old_conn = w["connectivity"]
            {next, acc} = observe(w, acc, acc.clock.())

            changed =
              old_key != next["lastProgressKey"] or old_status != next["status"] or
                old_conn != next["connectivity"] or
                w["lastDisconnectAt"] != next["lastDisconnectAt"]

            if changed and next != w, do: emit(acc, next, terminal?(next))
            put_watch(acc, next)
          end
      end
    end)
  end

  defp arm_watch(w, s, now, progress_changed?) do
    {w, s} = arm_deadline(w, s, now)
    stall_ms = value(w, "stallMs", 0)
    timeout_ms = value(w, "timeoutMs", 60_000)

    if connected?(w["connectivity"]) and stall_ms > 0 and stall_ms < timeout_ms do
      if progress_changed? or is_nil(w["stallTimer"]),
        do: arm_timer(cancel_timer(w, :stall), s, :stall, stall_ms),
        else: {w, s}
    else
      {cancel_timer(w, :stall), s}
    end
  end

  defp arm_deadline(w, s, now) do
    if is_nil(w["deadlineTimer"]) do
      arm_timer(w, s, :deadline, max(w["deadlineAt"] - now, 0))
    else
      {w, s}
    end
  end

  defp arm_timer(w, s, kind, ms) do
    token = make_ref()
    timer = Process.send_after(self(), {:watch_timer, w["id"], kind, token}, ms)
    {Map.merge(w, %{timer_key(kind, :ref) => timer, timer_key(kind, :token) => token}), s}
  end

  defp apply_transition(w, input, s, now, emit?) do
    {next, _progress_changed?} = SpireSwarm.RoundWatch.Transition.apply(w, input, now)
    next = if terminal?(next), do: cancel_timers(next), else: next
    if emit? and next != w, do: emit(s, next, terminal?(next))
    {next, s}
  end

  defp cancel_timers(w), do: w |> cancel_timer(:deadline) |> cancel_timer(:stall)

  defp cancel_timer(w, kind) do
    ref_key = timer_key(kind, :ref)
    if is_reference(w[ref_key]), do: Process.cancel_timer(w[ref_key])
    Map.merge(w, %{ref_key => nil, timer_key(kind, :token) => nil})
  end

  defp timer_key(kind, :ref), do: if(kind == :deadline, do: "deadlineTimer", else: "stallTimer")
  defp timer_key(kind, :token), do: if(kind == :deadline, do: "deadlineToken", else: "stallToken")

  defp put_watch(s, %{"kind" => "interactive"} = w) do
    if terminal?(w),
      do: %{s | watches: Map.delete(s.watches, w["id"])},
      else: %{s | watches: Map.put(s.watches, w["id"], w)}
  end

  defp put_watch(s, %{"kind" => "durable"} = w) do
    if terminal?(w) do
      id = w["id"]
      order = Enum.reject(s.settled_order, &(&1 == id)) ++ [id]
      settled = Map.put(s.settled_watches, id, w)
      evicted = Enum.take(order, max(length(order) - 64, 0))
      order = Enum.drop(order, max(length(order) - 64, 0))

      %{
        s
        | watches: Map.delete(s.watches, id),
          settled_watches: Map.drop(settled, evicted),
          settled_order: order
      }
    else
      %{s | watches: Map.put(s.watches, w["id"], w)}
    end
  end

  defp put_watch(s, w), do: %{s | watches: Map.put(s.watches, w["id"], w)}

  defp emit(s, w, settled),
    do:
      s.emit.(%{"event" => "round_watch_event", "watch" => public_watch(w), "settled" => settled})

  defp public_watch(w),
    do: Map.drop(w, ["deadlineTimer", "deadlineToken", "stallTimer", "stallToken"])

  defp terminal?(w), do: w["status"] not in [nil, "active"]
  defp value(m, k, default), do: Map.get(m, k, Map.get(m, String.to_atom(k), default))

  defp connected?(c),
    do: SpireSwarm.RoundWatch.Transition.connected?(c)
end

defmodule SpireSwarm.RoundWatch.Transition do
  @moduledoc false

  def connected?(c),
    do:
      c in [
        "connected",
        "synced",
        "connected_peers",
        "direct_peers_only",
        "relay_only",
        "syncing"
      ]

  def apply(w, input, now) do
    cond do
      terminal?(w) ->
        {w, false}

      now >= w["deadlineAt"] ->
        reason =
          if w["kind"] == "durable" and
               (w["interveningDisconnect"] == true or not connected?(w["connectivity"])),
             do: "Watch deadline expired while disconnected.",
             else: "Watch deadline expired."

        {finish(w, if(w["kind"] == "interactive", do: "timeout", else: "timed_out"), reason, now),
         false}

      match?({:cancel, _}, input) ->
        {:cancel, reason} = input

        {finish(
           w,
           if(w["kind"] == "interactive", do: "canceled", else: "watch_canceled"),
           reason,
           now
         ), false}

      match?({:observe, _, _}, input) ->
        observe(w, input, now)

      input == :deadline ->
        reason =
          if w["kind"] == "durable" and
               (w["interveningDisconnect"] == true or not connected?(w["connectivity"])),
             do: "Watch deadline expired while disconnected.",
             else: "Watch deadline expired."

        {finish(w, if(w["kind"] == "interactive", do: "timeout", else: "timed_out"), reason, now),
         false}

      input == :stall_timeout ->
        stall_ms = value(w, "stallMs", 0)
        timeout_ms = value(w, "timeoutMs", 60_000)
        no_progress = max(now - (w["lastConnectedProgressAt"] || now), 0)

        cond do
          w["kind"] == "durable" and not connected?(w["connectivity"]) ->
            {Map.merge(w, %{"interveningDisconnect" => true, "lastConnectedProgressAt" => nil}),
             false}

          not connected?(w["connectivity"]) or stall_ms <= 0 or stall_ms >= timeout_ms or
              no_progress < stall_ms ->
            {Map.put(w, "noProgressMs", no_progress), false}

          true ->
            {finish(
               Map.put(w, "noProgressMs", no_progress),
               "stalled",
               "No round progress for #{no_progress} ms.",
               now
             ), false}
        end

      true ->
        {w, false}
    end
  end

  defp observe(w, {:observe, progress, connectivity}, now) do
    connected = connected?(connectivity)
    durable = w["kind"] == "durable"

    hard_disconnect =
      connectivity in [
        "disconnected",
        "closed",
        "admission_rejected",
        "engine_mismatch",
        "control_failed"
      ]

    cond do
      durable and not connected ->
        next =
          Map.merge(w, %{
            "connectivity" => connectivity,
            "interveningDisconnect" => true,
            "lastConnectedProgressAt" => nil,
            "progress" => progress
          })

        next =
          if w["connectivity"] != connectivity or is_nil(w["lastDisconnectAt"]),
            do:
              Map.merge(next, %{"lastDisconnectAt" => now, "lastDisconnectReason" => connectivity}),
            else: next

        {next, false}

      progress["complete"] == true and not connected and not durable ->
        {finish(
           Map.merge(w, %{
             "connectivity" => connectivity,
             "progress" => progress,
             "lastConnectedProgressAt" => nil,
             "cachedOffline" => true,
             "offlineLabel" => "cached_offline"
           }),
           "completed",
           progress["reason"],
           now
         ), true}

      progress["paused"] == true ->
        observe_terminal(w, progress, "paused", connectivity, now)

      progress["canceled"] == true ->
        observe_terminal(w, progress, "canceled", connectivity, now)

      hard_disconnect and not durable ->
        remaining = max(w["deadlineAt"] - now, 0)

        {finish(
           Map.merge(w, %{
             "interveningDisconnect" => true,
             "remainingTimeoutMs" => remaining,
             "connectivity" => connectivity,
             "lastDisconnectAt" => now,
             "lastDisconnectReason" => connectivity,
             "progress" => progress
           }),
           "disconnected",
           "Connection lost before the round settled.",
           now
         ), false}

      progress["complete"] == true and connected ->
        observe_terminal(w, progress, "completed", connectivity, now)

      not connected ->
        {Map.merge(w, %{"connectivity" => connectivity, "progress" => progress}), false}

      true ->
        key = progress["progressKey"]
        changed = key != w["lastProgressKey"]

        next =
          Map.merge(w, %{
            "connectivity" => connectivity,
            "progress" => progress,
            "lastObservation" => progress,
            "lastObservationAt" => now,
            "lastObservationConnectivity" => connectivity,
            "lastProgressKey" => key
          })

        next =
          if changed,
            do: Map.merge(next, %{"lastProgressAt" => now, "lastConnectedProgressAt" => now}),
            else:
              if(is_nil(w["lastConnectedProgressAt"]),
                do: Map.put(next, "lastConnectedProgressAt", now),
                else: next
              )

        {next, changed}
    end
  end

  defp observe_terminal(w, progress, status, connectivity, now) do
    status = if status == "completed", do: status, else: status

    next = Map.merge(w, %{"progress" => progress, "connectivity" => connectivity})

    next =
      if connected?(connectivity) do
        Map.merge(next, %{
          "lastObservation" => progress,
          "lastObservationAt" => now,
          "lastObservationConnectivity" => connectivity,
          "lastProgressKey" => progress["progressKey"],
          "lastProgressAt" => now,
          "lastConnectedProgressAt" => now
        })
      else
        next
      end

    {finish(next, status, progress["reason"], now), true}
  end

  defp finish(w, status, reason, now) do
    Map.merge(w, %{
      "status" => status,
      "reason" => reason,
      "settledAt" => now,
      "errorCode" => error(status),
      "eventKind" => event(status),
      "completedAt" => if(status == "completed", do: now, else: nil)
    })
  end

  defp terminal?(w), do: w["status"] not in [nil, "active"]
  defp value(m, k, default), do: Map.get(m, k, Map.get(m, String.to_atom(k), default))

  defp error("stalled"), do: "ROUND_STALLED"
  defp error("paused"), do: "ROUND_PAUSED"
  defp error("canceled"), do: "ROUND_CANCELED"
  defp error("disconnected"), do: "DISCONNECTED"
  defp error("timeout"), do: "WAIT_TIMEOUT"
  defp error(_), do: nil
  defp event("completed"), do: "round_completed"
  defp event("stalled"), do: "round_stalled"
  defp event("paused"), do: "round_paused"
  defp event("canceled"), do: "round_canceled"
  defp event("timed_out"), do: "watch_timeout"
  defp event("timeout"), do: "watch_timeout"
  defp event("disconnected"), do: "round_disconnected"
  defp event(_), do: nil
end
