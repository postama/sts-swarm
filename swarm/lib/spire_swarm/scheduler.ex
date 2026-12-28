defmodule SpireSwarm.Scheduler.SlotDriver do
  @moduledoc """
  Behaviour abstracting compute-slot execution (e.g. `tactical_experience_worker.mjs`
  in the browser, or an in-memory driver in `mix test`).
  """

  @callback start_chunk(scheduler_pid :: pid(), slot :: non_neg_integer(), job :: map()) ::
              :ok | {:error, term()}
  @callback cancel_slot(slot :: non_neg_integer()) :: :ok
end

defmodule SpireSwarm.Scheduler.BrowserSlotDriver do
  @moduledoc false
  @behaviour SpireSwarm.Scheduler.SlotDriver

  alias SpireSwarm.Transport

  @impl true
  def start_chunk(_scheduler, slot, job) do
    event = %{
      "event" => "slot_start",
      "slot" => slot,
      "manifest_id" => job.manifest_id,
      "chunk_index" => job.chunk_index
    }

    Transport.send_event(
      if job[:input_digest], do: Map.put(event, "input_digest", job.input_digest), else: event
    )

    :ok
  end

  @impl true
  def cancel_slot(slot) do
    Transport.send_event(%{"event" => "slot_cancel", "slot" => slot})
    :ok
  end
end

defmodule SpireSwarm.Scheduler do
  @moduledoc """
  Reactive multi-series compute scheduler and lease-renewal manager.

  Replaces the 250 ms polling loop, `busySlots`, `renewals`, and `chunkRetryAt`
  maps in `compute.js` with an OTP GenServer that shares compute slots fairly
  across concurrent series (fewest busy slots + round-robin, prioritizing ready
  `eval` manifests) and manages per-slot lease renewal timers.
  """

  use GenServer

  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica

  @chunk_backoff_ms 20_000
  @preferred_grace_ms 3_000

  def start_link(opts) do
    {name, init_opts} = Keyword.pop(opts, :name)

    if name do
      GenServer.start_link(__MODULE__, init_opts, name: name)
    else
      GenServer.start_link(__MODULE__, init_opts)
    end
  end

  def mark_model_ready(
        scheduler,
        manifest_id,
        started_at_ms \\ System.system_time(:millisecond)
      ) do
    GenServer.cast(scheduler, {:model_ready, manifest_id, started_at_ms})
  end

  def wake(scheduler) do
    GenServer.cast(scheduler, :wake)
  end

  def update_peers(scheduler, peer_ids) when is_list(peer_ids) do
    GenServer.cast(scheduler, {:update_peers, peer_ids})
  end

  def renew_active_leases(scheduler, now_ms) do
    GenServer.call(scheduler, {:renew_active_leases, now_ms})
  end

  def complete_slot(scheduler, slot, manifest_id, chunk_index, digest, summary) do
    GenServer.call(scheduler, {:slot_complete, slot, manifest_id, chunk_index, digest, summary})
  end

  def drain(scheduler), do: GenServer.call(scheduler, :drain)

  def fail_slot(scheduler, slot, manifest_id, chunk_index, reason) do
    GenServer.cast(scheduler, {:slot_failed, slot, manifest_id, chunk_index, reason})
  end

  def status(scheduler) do
    GenServer.call(scheduler, :status)
  end

  @doc """
  Pure fair-scheduling selection function (matching `nextRunnableChunk` in `compute.js`).
  """
  @spec next_runnable_chunk([map()], map(), map()) :: map() | nil
  def next_runnable_chunk(runs, busy_slots, opts) do
    engine_version = Map.fetch!(opts, :engine_version)
    rank = Map.fetch!(opts, :rank)
    peers = max(1, Map.fetch!(opts, :peers))
    now_ms = Map.fetch!(opts, :now_ms)
    last_series = Map.get(opts, :last_series)

    {busy_by_series, busy_by_run} =
      Enum.reduce(busy_slots, {%{}, %{}}, fn {_slot, job}, {by_series, by_run} ->
        by_series = Map.update(by_series, job.series_id, 1, &(&1 + 1))

        by_run =
          Map.update(by_run, job.manifest_id, MapSet.new([job.chunk_index]), fn set ->
            MapSet.put(set, job.chunk_index)
          end)

        {by_series, by_run}
      end)

    ready_by_series =
      Enum.reduce(runs, %{}, fn run, acc ->
        manifest = run.manifest

        if manifest["engine_version"] != engine_version or
             run.done? or
             run.status != "active" or
             not run.model_ready? do
          acc
        else
          series = manifest["series_id"]
          incumbent = Map.get(acc, series)
          evaluation = manifest["phase"] == "eval"

          if incumbent && incumbent.evaluation && not evaluation do
            acc
          else
            busy_indices = Map.get(busy_by_run, manifest["id"], MapSet.new())
            job = pick_chunk_for_run(run, busy_indices, evaluation, rank, peers, now_ms)

            if job && better_job?(job, incumbent) do
              Map.put(acc, series, job)
            else
              acc
            end
          end
        end
      end)

    case Map.keys(ready_by_series) |> Enum.sort() do
      [] ->
        nil

      ordered ->
        fewest =
          ordered
          |> Enum.map(&Map.get(busy_by_series, &1, 0))
          |> Enum.min()

        tied = Enum.filter(ordered, &(Map.get(busy_by_series, &1, 0) == fewest))

        chosen_series =
          Enum.find(tied, fn series -> last_series == nil or series > last_series end) ||
            hd(tied)

        Map.fetch!(ready_by_series, chosen_series)
    end
  end

  defp pick_chunk_for_run(run, busy_indices, evaluation, rank, peers, now_ms) do
    manifest = run.manifest
    chunk_count = manifest["chunk_count"]
    grace_elapsed? = now_ms - run.started_at > @preferred_grace_ms
    retry_map = run.chunk_retry_at

    Enum.reduce_while(0..(chunk_count - 1), nil, fn index, fallback ->
      retry_at = Map.get(retry_map, index)

      cond do
        MapSet.member?(busy_indices, index) ->
          {:cont, fallback}

        is_integer(retry_at) and retry_at > now_ms ->
          {:cont, fallback}

        not run.available_fun.(index, now_ms) ->
          {:cont, fallback}

        rem(index, peers) == rank ->
          {:halt,
           %{
             manifest_id: manifest["id"],
             series_id: manifest["series_id"],
             chunk_index: index,
             evaluation: evaluation,
             preferred: true
           }}

        grace_elapsed? and fallback == nil ->
          {:cont,
           %{
             manifest_id: manifest["id"],
             series_id: manifest["series_id"],
             chunk_index: index,
             evaluation: evaluation,
             preferred: false
           }}

        true ->
          {:cont, fallback}
      end
    end)
  end

  defp better_job?(_job, nil), do: true
  defp better_job?(%{evaluation: true}, %{evaluation: false}), do: true

  defp better_job?(%{evaluation: eval, preferred: true}, %{evaluation: eval, preferred: false}),
    do: true

  defp better_job?(_job, _incumbent), do: false

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 20)

    state = %{
      peer_id: Keyword.fetch!(opts, :peer_id),
      engine_version: Keyword.fetch!(opts, :engine_version),
      slot_count: Keyword.fetch!(opts, :slot_count),
      replica: Keyword.fetch!(opts, :replica),
      driver: Keyword.fetch!(opts, :driver),
      broadcast_fun: Keyword.get(opts, :broadcast_fun, fn _msg -> :ok end),
      peers_fun: Keyword.get(opts, :peers_fun, fn -> [] end),
      peer_ids: Keyword.get(opts, :peer_ids, nil),
      clock_fun: Keyword.get(opts, :clock_fun, fn -> System.system_time(:millisecond) end),
      lease_renew_ms: Keyword.get(opts, :lease_renew_ms, div(Protocol.max_lease_ms(), 3)),
      chunk_backoff_ms: Keyword.get(opts, :chunk_backoff_ms, @chunk_backoff_ms),
      model_ready: Keyword.get(opts, :model_ready, %{}),
      chunk_retry_at: %{},
      busy_slots: %{},
      draining: false,
      renewal_timers: %{},
      wake_timer: nil,
      last_series: nil
    }

    {:ok, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    slots =
      for slot <- 0..(state.slot_count - 1) do
        case Map.get(state.busy_slots, slot) do
          nil ->
            %{slot: slot, status: :ready, manifest_id: nil, chunk_index: nil}

          job ->
            %{
              slot: slot,
              status: :running,
              manifest_id: job.manifest_id,
              chunk_index: job.chunk_index
            }
        end
      end

    {:reply, %{slots: slots, busy_count: map_size(state.busy_slots), draining: state.draining},
     state}
  end

  def handle_call(:drain, _from, state) do
    if state.wake_timer, do: Process.cancel_timer(state.wake_timer)
    state = %{state | draining: true, wake_timer: nil}
    {:reply, %{draining: true, busy_count: map_size(state.busy_slots)}, state}
  end

  def handle_call({:renew_active_leases, now_ms}, _from, state) do
    renewed =
      Enum.count(state.busy_slots, fn {_slot, job} ->
        leases = Replica.leases(state.replica, job.manifest_id, now_ms)
        current = Enum.find(leases, &(&1["chunk_index"] == job.chunk_index))

        if current == nil or current["peer_id"] == state.peer_id do
          claim_chunk(state, job.manifest_id, job.chunk_index, now_ms)
        else
          false
        end
      end)

    {:reply, renewed, state}
  end

  def handle_call({:slot_complete, slot, manifest_id, chunk_index, digest, summary}, _from, state) do
    case state.busy_slots[slot] do
      %{manifest_id: ^manifest_id, chunk_index: ^chunk_index} = job ->
        complete_job(state, slot, job, digest, summary)

      _ ->
        {:reply, {:ok, %{broadcasted: false, busy_count: map_size(state.busy_slots)}}, state}
    end
  end

  defp complete_job(state, slot, job, digest, summary) do
    state = release_slot(state, slot)

    body = %{
      "manifest_id" => job.manifest_id,
      "chunk_index" => job.chunk_index,
      "peer_id" => state.peer_id,
      "digest" => digest
    }

    {type, body} =
      case job do
        %{input_digest: _} ->
          {"gradient_result", body}

        %{reissue_revision: revision} ->
          {"result", Map.merge(body, %{"summary" => summary, "reissue_revision" => revision})}

        _ ->
          {"result", Map.put(body, "summary", summary)}
      end

    now_ms = state.clock_fun.()

    broadcasted =
      with {:ok, result} <- Protocol.wire_message(type, body),
           {:ok, outcome} when outcome in [:applied, :reissued] <-
             Replica.apply_message(state.replica, result, now_ms, "scheduler") do
        state.broadcast_fun.(result)
        true
      else
        _ -> false
      end

    state = schedule_slots(state)
    {:reply, {:ok, %{broadcasted: broadcasted, busy_count: map_size(state.busy_slots)}}, state}
  end

  @impl true
  def handle_cast({:model_ready, manifest_id, started_at_ms}, state) do
    state = put_in(state.model_ready[manifest_id], started_at_ms)
    {:noreply, schedule_slots(state)}
  end

  def handle_cast({:update_peers, peer_ids}, state) do
    {:noreply, schedule_slots(%{state | peer_ids: peer_ids})}
  end

  def handle_cast(:wake, state) do
    {:noreply, schedule_slots(state)}
  end

  def handle_cast({:slot_failed, slot, manifest_id, chunk_index, _reason}, state) do
    case state.busy_slots[slot] do
      %{manifest_id: ^manifest_id, chunk_index: ^chunk_index} when state.draining ->
        {:noreply, release_slot(state, slot)}

      %{manifest_id: ^manifest_id, chunk_index: ^chunk_index} ->
        state = release_slot(state, slot)
        retry_at = state.clock_fun.() + state.chunk_backoff_ms
        state = put_in(state.chunk_retry_at[{manifest_id, chunk_index}], retry_at)
        Process.send_after(self(), :wake_after_backoff, state.chunk_backoff_ms)
        {:noreply, schedule_slots(state)}

      _ ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_info({:renew_lease, slot, manifest_id, chunk_index}, state) do
    case Map.get(state.busy_slots, slot) do
      %{manifest_id: ^manifest_id, chunk_index: ^chunk_index} ->
        now_ms = state.clock_fun.()

        leases = Replica.leases(state.replica, manifest_id, now_ms)
        current = Enum.find(leases, &(&1["chunk_index"] == chunk_index))

        if current == nil or current["peer_id"] == state.peer_id do
          claim_chunk(state, manifest_id, chunk_index, now_ms)
        end

        timer =
          Process.send_after(
            self(),
            {:renew_lease, slot, manifest_id, chunk_index},
            state.lease_renew_ms
          )

        {:noreply, put_in(state.renewal_timers[slot], timer)}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info(:wake_after_backoff, state) do
    {:noreply, schedule_slots(%{state | wake_timer: nil})}
  end

  @impl true
  def terminate(_reason, state) do
    if state.wake_timer, do: Process.cancel_timer(state.wake_timer)

    for {slot, timer} <- state.renewal_timers do
      Process.cancel_timer(timer)
      state.driver.cancel_slot(slot)
    end

    :ok
  end

  # --- Internal scheduling ---

  defp schedule_slots(%{draining: true} = state), do: state

  defp schedule_slots(state) do
    now_ms = state.clock_fun.()
    summaries = Replica.list_active_manifest_summaries(state.replica, state.engine_version)
    state = prune_completed_state(state, summaries, now_ms)

    state =
      Enum.reduce(0..(state.slot_count - 1), state, fn slot, acc ->
        if Map.has_key?(acc.busy_slots, slot) do
          acc
        else
          case pick_next_job(acc, summaries) do
            nil ->
              acc

            job ->
              claim_now_ms = acc.clock_fun.()

              if claim_chunk(acc, job.manifest_id, job.chunk_index, claim_now_ms) do
                case acc.driver.start_chunk(self(), slot, job) do
                  :ok ->
                    timer =
                      Process.send_after(
                        self(),
                        {:renew_lease, slot, job.manifest_id, job.chunk_index},
                        acc.lease_renew_ms
                      )

                    %{
                      acc
                      | last_series: job.series_id,
                        busy_slots: Map.put(acc.busy_slots, slot, job),
                        renewal_timers: Map.put(acc.renewal_timers, slot, timer),
                        chunk_retry_at:
                          Map.delete(acc.chunk_retry_at, {job.manifest_id, job.chunk_index})
                    }

                  {:error, _} ->
                    acc
                end
              else
                acc
              end
          end
        end
      end)

    maybe_arm_lease_wake(state)
  end

  defp prune_completed_state(state, summaries, now_ms) do
    active_ids =
      for summary <- summaries,
          summary.lifecycle["status"] != "canceled",
          summary.result_count < summary.manifest["chunk_count"] or
            Map.get(summary, :reissue_count, 0) > 0,
          into: MapSet.new() do
        summary.manifest["id"]
      end

    model_ready =
      if map_size(state.model_ready) > MapSet.size(active_ids) do
        Map.filter(state.model_ready, fn {id, _ts} -> MapSet.member?(active_ids, id) end)
      else
        state.model_ready
      end

    chunk_retry_at =
      if map_size(state.chunk_retry_at) > 0 do
        Map.filter(state.chunk_retry_at, fn {{id, _idx}, ts} ->
          ts > now_ms and MapSet.member?(active_ids, id)
        end)
      else
        state.chunk_retry_at
      end

    %{state | model_ready: model_ready, chunk_retry_at: chunk_retry_at}
  end

  defp maybe_arm_lease_wake(state) do
    if map_size(state.busy_slots) < state.slot_count do
      now_ms = state.clock_fun.()

      next_expiry =
        Replica.next_lease_expiry(
          state.replica,
          state.engine_version,
          state.model_ready,
          now_ms
        )

      if is_integer(next_expiry) do
        if state.wake_timer, do: Process.cancel_timer(state.wake_timer)
        delay = max(25, next_expiry - now_ms + 25)
        %{state | wake_timer: Process.send_after(self(), :wake_after_backoff, delay)}
      else
        state
      end
    else
      state
    end
  end

  defp pick_next_job(state, summaries) do
    now_ms = state.clock_fun.()
    remote_peers = if is_list(state.peer_ids), do: state.peer_ids, else: state.peers_fun.()
    peer_ids = Enum.uniq([state.peer_id | remote_peers]) |> Enum.sort()
    rank = Enum.find_index(peer_ids, &(&1 == state.peer_id)) || 0
    peers = max(1, length(peer_ids))

    {busy_by_series, busy_by_run} =
      Enum.reduce(state.busy_slots, {%{}, %{}}, fn {_slot, job}, {by_series, by_run} ->
        by_series = Map.update(by_series, job.series_id, 1, &(&1 + 1))

        by_run =
          Map.update(by_run, job.manifest_id, MapSet.new([job.chunk_index]), fn set ->
            MapSet.put(set, job.chunk_index)
          end)

        {by_series, by_run}
      end)

    ready_by_series =
      Enum.reduce(summaries, %{}, fn summary, acc ->
        manifest = summary.manifest
        id = manifest["id"]
        started_at = Map.get(state.model_ready, id)

        if manifest["engine_version"] != state.engine_version or
             (summary.result_count >= manifest["chunk_count"] and
                Map.get(summary, :reissue_count, 0) == 0) or
             summary.lifecycle["status"] != "active" or
             started_at == nil do
          acc
        else
          series = manifest["series_id"]
          incumbent = Map.get(acc, series)
          evaluation = manifest["phase"] == "eval"

          if incumbent && incumbent.evaluation && not evaluation do
            acc
          else
            busy_indices = Map.get(busy_by_run, id, MapSet.new())

            retry_for_run =
              for {{^id, idx}, ts} <- state.chunk_retry_at, into: %{}, do: {idx, ts}

            grace_elapsed? =
              manifest["phase"] == "gradient" or now_ms - started_at > @preferred_grace_ms

            job =
              case Replica.find_available_chunk(
                     state.replica,
                     id,
                     busy_indices,
                     retry_for_run,
                     grace_elapsed?,
                     rank,
                     peers,
                     now_ms
                   ) do
                {:preferred, index} ->
                  %{
                    manifest_id: id,
                    series_id: series,
                    chunk_index: index,
                    evaluation: evaluation,
                    preferred: true
                  }

                {:fallback, index} ->
                  %{
                    manifest_id: id,
                    series_id: series,
                    chunk_index: index,
                    evaluation: evaluation,
                    preferred: false
                  }

                nil ->
                  nil
              end

            if job && better_job?(job, incumbent) do
              job =
                cond do
                  manifest["phase"] == "gradient" ->
                    Map.put(job, :input_digest, manifest["input_digest"])

                  job.chunk_index in Map.get(summary.lifecycle, "reissue_chunks", []) ->
                    Map.put(job, :reissue_revision, summary.lifecycle["revision"])

                  true ->
                    job
                end

              Map.put(acc, series, job)
            else
              acc
            end
          end
        end
      end)

    case Map.keys(ready_by_series) |> Enum.sort() do
      [] ->
        nil

      ordered ->
        fewest =
          ordered
          |> Enum.map(&Map.get(busy_by_series, &1, 0))
          |> Enum.min()

        tied = Enum.filter(ordered, &(Map.get(busy_by_series, &1, 0) == fewest))

        chosen_series =
          Enum.find(tied, fn series -> state.last_series == nil or series > state.last_series end) ||
            hd(tied)

        Map.fetch!(ready_by_series, chosen_series)
    end
  end

  defp claim_chunk(state, manifest_id, chunk_index, now_ms) do
    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => manifest_id,
        "chunk_index" => chunk_index,
        "peer_id" => state.peer_id,
        "ttl_ms" => Protocol.max_lease_ms()
      })

    case Replica.apply_message(state.replica, claim, now_ms, "scheduler") do
      {:ok, :applied} ->
        state.broadcast_fun.(claim)
        true

      _ ->
        false
    end
  end

  defp release_slot(state, slot) do
    if timer = Map.get(state.renewal_timers, slot), do: Process.cancel_timer(timer)

    %{
      state
      | busy_slots: Map.delete(state.busy_slots, slot),
        renewal_timers: Map.delete(state.renewal_timers, slot)
    }
  end
end
