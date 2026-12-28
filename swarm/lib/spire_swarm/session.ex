defmodule SpireSwarm.Session do
  @moduledoc """
  Coordinates learner jobs, blob retention, and prefetching against the replica.
  """

  use GenServer

  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica
  alias SpireSwarm.Transport

  @default_name :spire_swarm_session
  @model_retention_rounds 3
  @prefetch_limit 3
  @initial_backoff_ms 5_000
  @max_backoff_ms 300_000
  @tick_interval_ms 1_000
  @reissue_deadline_ms 15_000
  @reissue_cooldown_ms 30_000

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)

    if name do
      GenServer.start_link(__MODULE__, init_opts, name: name)
    else
      GenServer.start_link(__MODULE__, init_opts)
    end
  end

  def configure(server \\ @default_name, opts) when is_map(opts) do
    GenServer.call(server, {:configure, opts})
  end

  def reset(server \\ @default_name) do
    GenServer.call(server, :reset)
  end

  def record_message(
        server \\ @default_name,
        message,
        local_peer_id,
        now_ms \\ System.system_time(:millisecond)
      ) do
    GenServer.call(server, {:record_message, message, local_peer_id, now_ms})
  end

  def set_flags(server \\ @default_name, flags) when is_map(flags) do
    GenServer.cast(server, {:set_flags, flags})
  end

  def set_authorized_series(server \\ @default_name, series_ids) do
    GenServer.call(server, {:set_authorized_series, series_ids})
  end

  def set_paused_series(server \\ @default_name, series_ids) do
    GenServer.call(server, {:set_paused_series, series_ids})
  end

  def set_auto_tick(server \\ @default_name, enabled?) when is_boolean(enabled?) do
    GenServer.call(server, {:set_auto_tick, enabled?})
  end

  def on_peer_ready(server \\ @default_name) do
    GenServer.cast(server, :on_peer_ready)
  end

  def mark_model_loaded(server \\ @default_name, manifest_id, loaded?) do
    GenServer.cast(server, {:mark_model_loaded, manifest_id, loaded?})
  end

  def queue_prefetch(server \\ @default_name, digest) do
    GenServer.cast(server, {:queue_prefetch, digest})
  end

  def prefetch_done(server \\ @default_name, digest, outcome) do
    GenServer.cast(server, {:prefetch_done, digest, outcome})
  end

  def prune_done(server \\ @default_name, digests, ok?) do
    GenServer.cast(server, {:prune_done, digests, ok?})
  end

  def tick(server \\ @default_name, now_ms \\ System.system_time(:millisecond)) do
    GenServer.call(server, {:tick, now_ms})
  end

  def state_snapshot(server \\ @default_name) do
    GenServer.call(server, :state_snapshot)
  end

  # --- Pure retention helpers ---

  @spec needs_model_bytes?(Replica.Entry.t() | map()) :: boolean()
  def needs_model_bytes?(%Replica.Entry{} = entry) do
    done? = map_size(entry.results) >= entry.manifest["chunk_count"]

    entry.lifecycle["status"] != "canceled" and
      (not done? or (entry.manifest["phase"] == "train" and entry.training == nil))
  end

  def needs_model_bytes?(
        %{
          manifest: manifest,
          lifecycle: lifecycle,
          training: training,
          result_count: result_count
        } = summary
      ) do
    done? = result_count >= manifest["chunk_count"] and Map.get(summary, :reissue_count, 0) == 0

    lifecycle["status"] != "canceled" and
      (not done? or (manifest["phase"] == "train" and training == nil))
  end

  @spec obsolete_blobs([Replica.Entry.t()], %{optional(String.t()) => pos_integer()}) :: [
          String.t()
        ]
  def obsolete_blobs(entries, trained_rounds) do
    {keep, obsolete} =
      Enum.reduce(entries, {MapSet.new(), MapSet.new()}, fn entry, {keep, obsolete} ->
        manifest = entry.manifest
        done? = map_size(entry.results) >= manifest["chunk_count"]
        latest = Map.get(trained_rounds, manifest["series_id"], 0)
        final? = manifest["eval_panel"] == "final"
        keep_exp? = final? or manifest["round"] > latest - manifest["tactical_replay_rounds"]

        {keep, obsolete} =
          Enum.reduce(Map.values(entry.results), {keep, obsolete}, fn %{"digest" => digest},
                                                                      {k, o} ->
            if keep_exp?, do: {MapSet.put(k, digest), o}, else: {k, MapSet.put(o, digest)}
          end)

        keep_model? = final? or manifest["round"] > latest - @model_retention_rounds
        model_rev = manifest["model_revision"]

        {keep, obsolete} =
          if keep_model? or not done?,
            do: {MapSet.put(keep, model_rev), obsolete},
            else: {keep, MapSet.put(obsolete, model_rev)}

        case entry.training do
          nil ->
            {keep, obsolete}

          training ->
            t_model = training["model_revision"]
            t_analytics = training["analytics_revision"]

            {keep, obsolete} =
              if keep_model?,
                do: {MapSet.put(keep, t_model), obsolete},
                else: {keep, MapSet.put(obsolete, t_model)}

            {MapSet.put(keep, t_analytics), obsolete}
        end
      end)

    obsolete
    |> MapSet.difference(keep)
    |> MapSet.to_list()
    |> Enum.sort()
  end

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 20)
    replica = Keyword.get(opts, :replica, :spire_swarm_replica)
    emit_fun = Keyword.get(opts, :emit_fun, &Transport.send_event/1)
    auto_tick? = Keyword.get(opts, :auto_tick, false)
    reissue_deadline_ms = Keyword.get(opts, :reissue_deadline_ms, @reissue_deadline_ms)
    reissue_cooldown_ms = Keyword.get(opts, :reissue_cooldown_ms, @reissue_cooldown_ms)

    state =
      fresh_state(replica, emit_fun, auto_tick?, reissue_deadline_ms, reissue_cooldown_ms)

    {:ok, state}
  end

  defp fresh_state(replica, emit_fun, auto_tick?, reissue_deadline_ms, reissue_cooldown_ms) do
    %{
      replica: replica,
      emit_fun: emit_fun,
      auto_tick: auto_tick?,
      reissue_deadline_ms: reissue_deadline_ms,
      reissue_cooldown_ms: reissue_cooldown_ms,
      tick_timer: nil,
      can_sign: false,
      authorized_series: nil,
      paused_series: MapSet.new(),
      locked: false,
      clearing: false,
      applying_sync: false,
      busy: false,
      updating: false,
      learner_job: nil,
      gradient_waiter: nil,
      has_compute_peers: false,
      has_ready_peers: false,
      offered_blobs: MapSet.new(),
      trained_rounds: %{},
      model_loaded: MapSet.new(),
      advance_retry: %{},
      missing_chunks: %{},
      pending_prefetch: :queue.new(),
      pending_prefetch_set: MapSet.new(),
      prefetching: MapSet.new(),
      next_prefetch_at: 0,
      pruning: false,
      prune_at: nil
    }
  end

  @impl true
  def handle_call({:configure, opts}, _from, state) do
    cancel_timer(state.tick_timer)
    cancel_gradient_waiter(state)
    auto_tick? = Map.get(opts, "auto_tick", Map.get(opts, :auto_tick, true))
    can_sign = Map.get(opts, "can_sign", Map.get(opts, :can_sign, false))

    authorized_series =
      opts
      |> Map.get("authorized_series", Map.get(opts, :authorized_series, nil))
      |> parse_authorized_series()

    paused_series =
      opts
      |> Map.get("paused_series", Map.get(opts, :paused_series, []))
      |> parse_series_set()

    reissue_deadline_ms =
      Map.get(
        opts,
        "reissue_deadline_ms",
        Map.get(opts, :reissue_deadline_ms, state.reissue_deadline_ms)
      )

    reissue_cooldown_ms =
      Map.get(
        opts,
        "reissue_cooldown_ms",
        Map.get(opts, :reissue_cooldown_ms, state.reissue_cooldown_ms)
      )

    next =
      fresh_state(
        state.replica,
        state.emit_fun,
        auto_tick?,
        reissue_deadline_ms,
        reissue_cooldown_ms
      )
      |> Map.put(:can_sign, can_sign)
      |> Map.put(:authorized_series, authorized_series)
      |> Map.put(:paused_series, paused_series)
      |> maybe_arm_tick()

    {:reply, %{"ok" => true}, next}
  end

  def handle_call({:set_authorized_series, series_ids}, _from, state) do
    authorized = parse_authorized_series(series_ids)
    next = %{state | authorized_series: authorized}
    {:reply, %{"ok" => true}, cancel_invalid_gradient(next)}
  end

  def handle_call({:set_paused_series, series_ids}, _from, state) do
    paused = parse_series_set(series_ids)
    next = %{state | paused_series: paused}
    {:reply, %{"ok" => true}, cancel_invalid_gradient(next)}
  end

  def handle_call({:set_auto_tick, enabled?}, _from, state) when is_boolean(enabled?) do
    next =
      if enabled? do
        state = %{state | auto_tick: true}
        if state.tick_timer == nil, do: maybe_arm_tick(state), else: state
      else
        cancel_timer(state.tick_timer)
        %{state | auto_tick: false, tick_timer: nil}
      end

    {:reply, %{"ok" => true}, next}
  end

  def handle_call(:reset, _from, state) do
    cancel_timer(state.tick_timer)
    cancel_gradient_waiter(state)

    next =
      fresh_state(
        state.replica,
        state.emit_fun,
        state.auto_tick,
        state.reissue_deadline_ms,
        state.reissue_cooldown_ms
      )
      |> Map.put(:can_sign, state.can_sign)
      |> Map.put(:authorized_series, state.authorized_series)
      |> Map.put(:paused_series, state.paused_series)
      |> Map.put(:updating, state.updating)
      |> maybe_arm_tick()

    {:reply, %{"ok" => true}, next}
  end

  def handle_call({:record_message, message, local_peer_id, now_ms}, _from, state) do
    next = record(state, message, local_peer_id, now_ms)
    {:reply, %{"ok" => true, "offered_count" => MapSet.size(next.offered_blobs)}, next}
  end

  def handle_call({:tick, now_ms}, _from, state) do
    {actions, next} = run_tick(state, now_ms)
    {:reply, actions, next}
  end

  def handle_call(:state_snapshot, _from, state) do
    snap = %{
      "offered_blobs" => MapSet.to_list(state.offered_blobs) |> Enum.sort(),
      "trained_rounds" => state.trained_rounds,
      "advance_status" => Map.new(state.advance_retry, fn {id, info} -> {id, info.status} end),
      "prefetching" => MapSet.size(state.prefetching),
      "pending_prefetch" => MapSet.size(state.pending_prefetch_set),
      "auto_tick" => state.auto_tick,
      "authorized_series" =>
        if(state.authorized_series == nil,
          do: nil,
          else: MapSet.to_list(state.authorized_series) |> Enum.sort()
        ),
      "paused_series" => MapSet.to_list(state.paused_series) |> Enum.sort()
    }

    {:reply, snap, state}
  end

  # JS-friendly list calls via Popcorn.Proxy
  def handle_call(["configure", opts], from, state),
    do: handle_call({:configure, opts}, from, state)

  def handle_call(["set_authorized_series", series_ids], from, state),
    do: handle_call({:set_authorized_series, series_ids}, from, state)

  def handle_call(["set_paused_series", series_ids], from, state),
    do: handle_call({:set_paused_series, series_ids}, from, state)

  def handle_call(["set_auto_tick", enabled?], from, state) when is_boolean(enabled?),
    do: handle_call({:set_auto_tick, enabled?}, from, state)

  def handle_call(["reset"], from, state),
    do: handle_call(:reset, from, state)

  def handle_call(["record_messages", messages, local_peer_id], _from, state) do
    next =
      Enum.reduce(messages, state, fn
        [message, now_ms], acc ->
          record(acc, message, local_peer_id, now_ms)

        [%{"digest" => digest} = message, now_ms, true], acc ->
          if Enum.any?(acc.advance_retry, fn {_id, info} -> info.waiting_digest == digest end),
            do: record(acc, message, local_peer_id, now_ms),
            else: acc
      end)

    {:reply, :ok, next}
  end

  def handle_call(["publish_learner_job", job_id], _from, state) do
    case state.learner_job do
      %{job_id: ^job_id, publishing: false} = job ->
        if learner_publishable?(state, job) do
          {:reply, true, put_in(state.learner_job.publishing, true)}
        else
          {:reply, false, state}
        end

      _ ->
        {:reply, false, state}
    end
  end

  def handle_call(["recover_learner_report", id], _from, state) do
    allowed? =
      case Replica.get_manifest_meta(state.replica, id) do
        %{training: nil} = summary ->
          not state.updating and state.learner_job == nil and progression_allowed?(state, summary) and
            round_complete?(summary)

        _ ->
          false
      end

    {:reply, allowed?, state}
  end

  def handle_call(["plan_gradient_batch", job_id, id, digest], _from, state) do
    %{learner_job: job, gradient_waiter: waiter} = state

    if waiter == nil and state.has_compute_peers and not state.updating and
         training_job?(state, job_id) do
      {:reply,
       %{
         "id" => id,
         "parent_id" => job.manifest_id,
         "parent_revision" => job.revision,
         "input_digest" => digest,
         "ttl_ms" => Protocol.gradient_batch_ms()
       }, state}
    else
      {:reply, nil, state}
    end
  end

  def handle_call(["run_gradient_batch", job_id, batch], from, state) do
    %{learner_job: job, gradient_waiter: waiter} = state

    with true <-
           waiter == nil and state.has_compute_peers and not state.updating and
             training_job?(state, job_id),
         true <-
           batch["type"] == "gradient_batch" and batch["parent_id"] == job.manifest_id and
             batch["parent_revision"] == job.revision,
         {:ok, :applied} <-
           Replica.apply_message(
             state.replica,
             batch,
             System.system_time(:millisecond),
             "learner"
           ) do
      state.emit_fun.(%{"event" => "session_gradient_batch", "message" => batch})
      {:noreply, %{state | gradient_waiter: %{id: batch["id"], from: from}}}
    else
      _ -> {:reply, nil, state}
    end
  end

  def handle_call(["has_offered_blob", digest], _from, state) do
    {:reply, MapSet.member?(state.offered_blobs, digest), state}
  end

  def handle_call(["obsolete_blobs"], _from, state) do
    obsolete =
      Replica.obsolete_blobs(
        state.replica,
        state.trained_rounds,
        @model_retention_rounds,
        state.offered_blobs
      )

    {:reply, obsolete, state}
  end

  @impl true
  def handle_cast({:set_flags, flags}, state) do
    next =
      state
      |> maybe_put_flag(:can_sign, flags, "can_sign")
      |> maybe_put_flag(:locked, flags, "locked")
      |> maybe_put_flag(:clearing, flags, "clearing")
      |> maybe_put_flag(:applying_sync, flags, "applying_sync")
      |> maybe_put_flag(:busy, flags, "busy")
      |> maybe_put_flag(:updating, flags, "updating")
      |> maybe_put_flag(:has_ready_peers, flags, "has_ready_peers")
      |> maybe_put_flag(:has_compute_peers, flags, "has_compute_peers")

    if next.locked or next.clearing or not next.can_sign or not next.has_compute_peers do
      {:noreply, cancel_gradient_waiter(next)}
    else
      {:noreply, next}
    end
  end

  def handle_cast(:on_peer_ready, state) do
    next = %{state | has_ready_peers: true}

    next =
      Enum.reduce(state.advance_retry, next, fn {id, info}, acc ->
        if info.waiting_digest, do: do_reset_advance(acc, id), else: acc
      end)

    {_actions, next} = pump_prefetch(next, System.system_time(:millisecond))
    {:noreply, next}
  end

  def handle_cast({:mark_model_loaded, manifest_id, true}, state) do
    {:noreply, %{state | model_loaded: MapSet.put(state.model_loaded, manifest_id)}}
  end

  def handle_cast({:mark_model_loaded, manifest_id, false}, state) do
    {:noreply, %{state | model_loaded: MapSet.delete(state.model_loaded, manifest_id)}}
  end

  def handle_cast({:queue_prefetch, digest}, state) do
    {:noreply, do_queue_prefetch(state, digest)}
  end

  def handle_cast({:prefetch_done, digest, outcome}, state) do
    state = %{state | prefetching: MapSet.delete(state.prefetching, digest)}

    state =
      case outcome do
        :ok ->
          state = clear_waiting(state, digest)

          missing_chunks =
            Map.reject(state.missing_chunks, fn {_key, info} -> info.digest == digest end)

          %{state | missing_chunks: missing_chunks}

        :quota ->
          state = enqueue_prefetch(state, digest)
          %{state | next_prefetch_at: System.system_time(:millisecond) + @initial_backoff_ms}

        _ ->
          missing_chunks =
            Map.new(state.missing_chunks, fn {key, info} ->
              if info.digest == digest do
                {key, %{info | failed_prefetches: info.failed_prefetches + 1}}
              else
                {key, info}
              end
            end)

          %{state | missing_chunks: missing_chunks}
      end

    {_actions, next} = pump_prefetch(state, System.system_time(:millisecond))
    {:noreply, next}
  end

  def handle_cast({:prune_done, digests, ok?}, state) do
    state = %{state | pruning: false}

    next =
      if ok? do
        state
      else
        %{
          state
          | offered_blobs: Enum.reduce(digests, state.offered_blobs, &MapSet.put(&2, &1)),
            prune_at: System.system_time(:millisecond) + 30_000
        }
      end

    {:noreply, next}
  end

  def handle_cast({:gradient_event, %{"manifest_id" => id} = event}, state) do
    case state.gradient_waiter do
      %{id: ^id, from: from} ->
        GenServer.reply(from, event["digest"])
        {:noreply, %{state | gradient_waiter: nil}}

      _ ->
        {:noreply, state}
    end
  end

  # JS-friendly list casts via Popcorn.Proxy
  def handle_cast(["set_flags", flags], state), do: handle_cast({:set_flags, flags}, state)
  def handle_cast(["on_peer_ready"], state), do: handle_cast(:on_peer_ready, state)

  def handle_cast(["mark_model_loaded", manifest_id, loaded?], state),
    do: handle_cast({:mark_model_loaded, manifest_id, loaded?}, state)

  def handle_cast(["learner_job_done", job_id, outcome, now_ms], state) do
    case state.learner_job do
      %{job_id: ^job_id, manifest_id: id} ->
        state = cancel_gradient_waiter(state)
        state = %{state | learner_job: nil}

        next =
          case outcome do
            %{"missing_digest" => digest, "missing_chunk" => chunk} ->
              state
              |> defer_advance(
                id,
                "Waiting for experience #{String.slice(digest, 0, 8)}",
                digest,
                now_ms
              )
              |> track_missing_chunk(chunk, digest, now_ms)
              |> do_queue_prefetch(digest)

            %{"error" => error} ->
              defer_advance(state, id, "Training progression will retry", nil, now_ms, error)

            _ ->
              do_reset_advance(state, id)
          end

        emit_learner_status(next, id, job_id)
        {:noreply, next}

      _ ->
        {:noreply, state}
    end
  end

  def handle_cast(["queue_prefetch", digest], state),
    do: handle_cast({:queue_prefetch, digest}, state)

  def handle_cast(["prefetch_done", digest, "ok"], state),
    do: handle_cast({:prefetch_done, digest, :ok}, state)

  def handle_cast(["prefetch_done", digest, "quota"], state),
    do: handle_cast({:prefetch_done, digest, :quota}, state)

  def handle_cast(["prefetch_done", digest, _other], state),
    do: handle_cast({:prefetch_done, digest, :error}, state)

  def handle_cast(["prune_done", digests, ok?], state),
    do: handle_cast({:prune_done, digests, ok?}, state)

  @impl true
  def handle_info(:tick, state) do
    {_actions, next} = run_tick(state, System.system_time(:millisecond))
    {:noreply, maybe_arm_tick(%{next | tick_timer: nil})}
  end

  @impl true
  def terminate(_reason, state) do
    cancel_timer(state.tick_timer)
    :ok
  end

  # --- Internal orchestration ---

  defp run_tick(%{clearing: true} = state, _now_ms), do: {[], state}
  defp run_tick(%{applying_sync: true} = state, _now_ms), do: {[], state}

  defp run_tick(state, now_ms) do
    {prune_actions, state} = maybe_prune(state, now_ms)
    {prefetch_actions, state} = pump_prefetch(state, now_ms)
    {reissue_actions, state} = maybe_reissue_missing(state, now_ms)
    {learning_actions, state} = maybe_advance_or_prepare(state, now_ms)
    {prune_actions ++ prefetch_actions ++ reissue_actions ++ learning_actions, state}
  end

  defp record(state, message, local_peer_id, now_ms) do
    case message["type"] do
      "manifest" ->
        state
        |> offer_blob(message["model_revision"])
        |> consider_pruning(message, now_ms)

      "result" ->
        state = offer_blob(state, message["digest"])
        meta = Replica.get_manifest_meta(state.replica, message["manifest_id"])

        state =
          case meta do
            %{manifest: m} -> consider_pruning(state, m, now_ms)
            nil -> state
          end

        authorized_result? =
          case meta do
            %{manifest: %{"series_id" => series_id}} -> series_authorized?(state, series_id)
            _ -> state.authorized_series == nil
          end

        if message["peer_id"] != local_peer_id and authorized_result? do
          do_queue_prefetch(state, message["digest"])
        else
          state
        end

      "training" ->
        manifest_id = message["manifest_id"]

        missing_chunks =
          Map.reject(state.missing_chunks, fn {{m_id, _idx}, _info} -> m_id == manifest_id end)

        state =
          %{state | missing_chunks: missing_chunks}
          |> offer_blob(message["model_revision"])
          |> offer_blob(message["analytics_revision"])
          |> do_reset_advance(manifest_id)

        case Replica.get_manifest_meta(state.replica, message["manifest_id"]) do
          %{manifest: %{"series_id" => series, "round" => round}} ->
            trained = Map.update(state.trained_rounds, series, round, &max(&1, round))
            %{state | trained_rounds: trained} |> schedule_prune(now_ms)

          nil ->
            state
        end

      _ ->
        state
    end
  end

  defp maybe_reissue_missing(state, now_ms) do
    if not state.can_sign or not state.has_ready_peers or state.locked or state.busy or
         state.learner_job != nil or map_size(state.missing_chunks) == 0 do
      {[], state}
    else
      {actions, missing_chunks} =
        Enum.reduce(
          Enum.sort_by(state.missing_chunks, fn {key, _} -> key end),
          {[], state.missing_chunks},
          fn {{manifest_id, chunk_index} = key, info}, {acc, missing} ->
            eligible_reissue? =
              case Replica.get_manifest_meta(state.replica, manifest_id) do
                %{manifest: %{"series_id" => series_id}, lifecycle: lifecycle} ->
                  series_authorized?(state, series_id) and
                    lifecycle["status"] == "active" and
                    not series_paused?(state, series_id)

                _ ->
                  false
              end

            deadline_reached? =
              now_ms - info.first_seen_at >= state.reissue_deadline_ms or
                info.failed_prefetches >= 1

            cooldown_elapsed? =
              info.last_reissue_at == nil or
                now_ms - info.last_reissue_at >= state.reissue_cooldown_ms

            if eligible_reissue? and deadline_reached? and cooldown_elapsed? and
                 not MapSet.member?(state.prefetching, info.digest) do
              action = %{
                "event" => "session_reissue",
                "manifest_id" => manifest_id,
                "chunk_index" => chunk_index,
                "digest" => info.digest
              }

              state.emit_fun.(action)

              updated = %{info | last_reissue_at: now_ms, failed_prefetches: 0}
              {[action | acc], Map.put(missing, key, updated)}
            else
              {acc, missing}
            end
          end
        )

      {Enum.reverse(actions), %{state | missing_chunks: missing_chunks}}
    end
  end

  defp track_missing_chunk(
         state,
         %{"manifest_id" => m_id, "chunk_index" => idx},
         digest,
         now_ms
       )
       when is_binary(m_id) and is_integer(idx) and idx >= 0 and is_binary(digest) do
    key = {m_id, idx}

    entry =
      case Map.get(state.missing_chunks, key) do
        %{digest: ^digest} = existing ->
          existing

        _ ->
          %{
            digest: digest,
            first_seen_at: now_ms,
            last_reissue_at: nil,
            failed_prefetches: 0
          }
      end

    put_in(state.missing_chunks[key], entry)
  end

  defp track_missing_chunk(state, _missing_chunk, _digest, _now_ms), do: state

  defp maybe_prune(%{pruning: true} = state, _now_ms), do: {[], state}
  defp maybe_prune(%{prune_at: nil} = state, _now_ms), do: {[], state}
  defp maybe_prune(%{prune_at: at} = state, now_ms) when now_ms < at, do: {[], state}

  defp maybe_prune(state, _now_ms) do
    obsolete =
      Replica.obsolete_blobs(
        state.replica,
        state.trained_rounds,
        @model_retention_rounds,
        state.offered_blobs
      )

    if obsolete == [] do
      {[], %{state | prune_at: nil}}
    else
      offered = Enum.reduce(obsolete, state.offered_blobs, &MapSet.delete(&2, &1))
      pending_set = Enum.reduce(obsolete, state.pending_prefetch_set, &MapSet.delete(&2, &1))
      action = %{"event" => "session_prune_blobs", "digests" => obsolete}
      state.emit_fun.(action)

      {[action],
       %{
         state
         | offered_blobs: offered,
           pending_prefetch_set: pending_set,
           pruning: true,
           prune_at: nil
       }}
    end
  end

  defp pump_prefetch(state, now_ms) do
    if not state.has_ready_peers or not state.can_sign or state.clearing or state.pruning or
         now_ms < state.next_prefetch_at do
      {[], state}
    else
      do_pump_prefetch(state, [])
    end
  end

  defp do_pump_prefetch(state, actions) do
    if MapSet.size(state.prefetching) >= @prefetch_limit do
      {Enum.reverse(actions), state}
    else
      case :queue.out(state.pending_prefetch) do
        {:empty, _} ->
          {Enum.reverse(actions), %{state | pending_prefetch_set: MapSet.new()}}

        {{:value, digest}, rest} ->
          was_pending? = MapSet.member?(state.pending_prefetch_set, digest)

          state = %{
            state
            | pending_prefetch: rest,
              pending_prefetch_set: MapSet.delete(state.pending_prefetch_set, digest)
          }

          if was_pending? and MapSet.member?(state.offered_blobs, digest) and
               not MapSet.member?(state.prefetching, digest) do
            action = %{"event" => "session_prefetch", "digest" => digest}
            state.emit_fun.(action)
            state = %{state | prefetching: MapSet.put(state.prefetching, digest)}
            do_pump_prefetch(state, [action | actions])
          else
            do_pump_prefetch(state, actions)
          end
      end
    end
  end

  defp maybe_advance_or_prepare(state, now_ms) do
    summaries = Replica.list_manifest_summaries(state.replica)
    by_id = Map.new(summaries, fn s -> {s.manifest["id"], s} end)

    {actions, next} =
      Enum.reduce(summaries, {[], state}, fn summary, {actions, acc} ->
        m = summary.manifest
        id = m["id"]
        eligible? = progression_allowed?(acc, summary)
        loaded? = MapSet.member?(acc.model_loaded, id)

        actions =
          if needs_model_bytes?(summary) and not loaded? and
               (not round_complete?(summary) or eligible?) do
            action = %{"event" => "session_prepare_model", "manifest_id" => id}
            acc.emit_fun.(action)
            [action | actions]
          else
            actions
          end

        retry_at = get_in(acc.advance_retry, [id, :next_at]) || 0

        job =
          if eligible? and round_complete?(summary) and acc.learner_job == nil and
               not acc.busy and not acc.updating and now_ms >= retry_at do
            learner_work(summary, by_id, loaded?)
          end

        if job do
          job_id = System.unique_integer([:positive, :monotonic])

          action =
            Map.merge(job, %{
              "event" => "session_advance",
              "manifest_id" => id,
              "job_id" => job_id,
              "remote_gradients" => acc.has_compute_peers
            })

          acc.emit_fun.(action)

          next = %{
            acc
            | learner_job: %{
                job_id: job_id,
                manifest_id: id,
                revision: summary.lifecycle["revision"],
                work: job,
                replay_revisions:
                  Map.new(Map.get(job, "replay_ids", []), &{&1, by_id[&1].lifecycle["revision"]}),
                publishing: false
              }
          }

          {[action | actions], next}
        else
          {actions, acc}
        end
      end)

    {Enum.reverse(actions), next}
  end

  defp learner_work(%{manifest: m, training: nil}, by_id, true) do
    replay_ids =
      for round <- max(1, m["round"] - m["tactical_replay_rounds"] + 1)..m["round"],
          do: Protocol.round_id(m["series_id"], round)

    if Enum.all?(replay_ids, &round_complete?(by_id[&1])) do
      %{"kind" => "train", "replay_ids" => replay_ids}
    end
  end

  defp learner_work(%{training: nil}, _by_id, false), do: nil

  defp learner_work(%{manifest: m}, by_id, _loaded?) do
    eval = Protocol.eval_id(m["series_id"], m["round"])
    next = Protocol.round_id(m["series_id"], m["round"] + 1)

    cond do
      m["eval_runs"] > 0 and not Map.has_key?(by_id, eval) ->
        %{"kind" => "eval", "target_id" => eval}

      m["round"] < m["rounds"] and not Map.has_key?(by_id, next) ->
        %{"kind" => "next_round", "target_id" => next}

      true ->
        nil
    end
  end

  defp learner_publishable?(state, job) do
    case Replica.get_manifest_meta(state.replica, job.manifest_id) do
      %{lifecycle: %{"revision" => revision}} = summary when revision == job.revision ->
        progression_allowed?(state, summary) and round_complete?(summary) and
          case job.work do
            %{"kind" => "train"} ->
              summary.training == nil and
                Enum.all?(job.replay_revisions, fn {id, revision} ->
                  case Replica.get_manifest_meta(state.replica, id) do
                    %{lifecycle: %{"revision" => ^revision}} = replay -> round_complete?(replay)
                    _ -> false
                  end
                end)

            %{"target_id" => target} ->
              not state.updating and summary.training != nil and
                Replica.get_manifest_meta(state.replica, target) == nil
          end

      _ ->
        false
    end
  end

  defp training_job?(state, id) do
    case state.learner_job do
      %{job_id: ^id, publishing: false, work: %{"kind" => "train"}} = job ->
        learner_publishable?(state, job)

      _ ->
        false
    end
  end

  defp cancel_invalid_gradient(%{gradient_waiter: nil} = state), do: state

  defp cancel_invalid_gradient(state) do
    if learner_publishable?(state, state.learner_job),
      do: state,
      else: cancel_gradient_waiter(state)
  end

  defp cancel_gradient_waiter(%{gradient_waiter: nil} = state), do: state

  defp cancel_gradient_waiter(%{gradient_waiter: %{id: id, from: from}} = state) do
    Replica.expire_gradient_batch(state.replica, id)
    GenServer.reply(from, nil)
    %{state | gradient_waiter: nil}
  end

  defp progression_allowed?(state, %{manifest: m, lifecycle: lifecycle}) do
    state.can_sign and not state.locked and not state.clearing and
      m["phase"] == "train" and lifecycle["status"] == "active" and
      series_authorized?(state, m["series_id"]) and not series_paused?(state, m["series_id"]) and
      m["round"] >= Map.get(state.trained_rounds, m["series_id"], 0)
  end

  defp round_complete?(nil), do: false

  defp round_complete?(summary) do
    summary.result_count >= summary.manifest["chunk_count"] and summary.reissue_count == 0
  end

  defp defer_advance(state, id, status, digest, now_ms, error \\ nil) do
    previous = get_in(state.advance_retry, [id, :delay]) || 0
    delay = min(@max_backoff_ms, if(previous > 0, do: 2 * previous, else: @initial_backoff_ms))

    put_in(state.advance_retry[id], %{
      delay: delay,
      next_at: now_ms + delay,
      status: status,
      error: error,
      waiting_digest: digest
    })
  end

  defp clear_waiting(state, digest) do
    Enum.reduce(state.advance_retry, state, fn {id, info}, acc ->
      if info.waiting_digest == digest, do: do_reset_advance(acc, id), else: acc
    end)
  end

  defp emit_learner_status(state, id, job_id) do
    info = state.advance_retry[id] || %{}

    state.emit_fun.(%{
      "event" => "session_learner_status",
      "manifest_id" => id,
      "job_id" => job_id,
      "status" => info[:status],
      "error" => info[:error]
    })
  end

  defp offer_blob(state, digest) when is_binary(digest) do
    %{state | offered_blobs: MapSet.put(state.offered_blobs, digest)}
  end

  defp offer_blob(state, _), do: state

  defp consider_pruning(state, %{"eval_panel" => "final"}, _now_ms), do: state

  defp consider_pruning(state, manifest, now_ms) do
    latest = Map.get(state.trained_rounds, manifest["series_id"], 0)
    window = min(@model_retention_rounds, manifest["tactical_replay_rounds"])

    if manifest["round"] <= latest - window do
      schedule_prune(state, now_ms)
    else
      state
    end
  end

  defp schedule_prune(%{prune_at: nil} = state, now_ms), do: %{state | prune_at: now_ms}

  defp schedule_prune(%{prune_at: at} = state, now_ms),
    do: %{state | prune_at: min(at, now_ms)}

  defp do_reset_advance(state, manifest_id) do
    if Map.has_key?(state.advance_retry, manifest_id) do
      next = %{state | advance_retry: Map.delete(state.advance_retry, manifest_id)}
      emit_learner_status(next, manifest_id, nil)
      next
    else
      state
    end
  end

  defp do_queue_prefetch(state, digest) do
    if state.can_sign and
         not MapSet.member?(state.prefetching, digest) and
         not MapSet.member?(state.pending_prefetch_set, digest) do
      enqueue_prefetch(state, digest)
    else
      state
    end
  end

  defp enqueue_prefetch(state, digest) do
    %{
      state
      | pending_prefetch: :queue.in(digest, state.pending_prefetch),
        pending_prefetch_set: MapSet.put(state.pending_prefetch_set, digest)
    }
  end

  defp maybe_put_flag(state, key, map, str_key) do
    cond do
      Map.has_key?(map, key) -> Map.put(state, key, Map.fetch!(map, key))
      Map.has_key?(map, str_key) -> Map.put(state, key, Map.fetch!(map, str_key))
      true -> state
    end
  end

  defp parse_authorized_series(nil), do: nil
  defp parse_authorized_series(%MapSet{} = set), do: set

  defp parse_authorized_series(list) when is_list(list) do
    list |> Enum.filter(&is_binary/1) |> MapSet.new()
  end

  defp parse_authorized_series(_), do: MapSet.new()

  defp parse_series_set(%MapSet{} = set), do: set

  defp parse_series_set(list) when is_list(list) do
    list |> Enum.filter(&is_binary/1) |> MapSet.new()
  end

  defp parse_series_set(_), do: MapSet.new()

  defp series_authorized?(%{authorized_series: nil}, _series_id), do: true

  defp series_authorized?(%{authorized_series: set}, series_id) do
    is_binary(series_id) and MapSet.member?(set, series_id)
  end

  defp series_paused?(%{paused_series: set}, series_id) do
    is_binary(series_id) and MapSet.member?(set, series_id)
  end

  defp maybe_arm_tick(%{auto_tick: true} = state) do
    %{state | tick_timer: Process.send_after(self(), :tick, @tick_interval_ms)}
  end

  defp maybe_arm_tick(state), do: state

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(ref), do: Process.cancel_timer(ref)
end
