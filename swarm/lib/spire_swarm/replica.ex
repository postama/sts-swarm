defmodule SpireSwarm.Replica do
  @moduledoc """
  Authoritative in-memory replica of a swarm room's manifests, signed
  lifecycles, relative-TTL chunk leases, results, and training reports.

  Serializes all state mutations through a single OTP GenServer process and
  computes Protocol v3 anti-entropy `inventory/1` and `delta/2`.
  """

  use GenServer

  alias SpireSwarm.EngineVersion
  alias SpireSwarm.Protocol

  defmodule Entry do
    @moduledoc false
    defstruct [
      :manifest,
      :lifecycle,
      :training,
      :expiry_timer,
      leases: %{},
      results: %{},
      result_count: 0,
      reissue_chunks: MapSet.new()
    ]
  end

  @default_name :spire_swarm_replica

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    GenServer.start_link(__MODULE__, init_opts, name: name)
  end

  def configure(server \\ @default_name, authority, engine_version \\ EngineVersion.version()) do
    GenServer.call(server, {:configure, authority, engine_version})
  end

  def expire_gradient_batch(server, id) do
    GenServer.call(server, {:expire_gradient_batch, id})
  end

  def apply_message(
        server \\ @default_name,
        message,
        now_ms \\ System.system_time(:millisecond),
        source \\ "live"
      ) do
    GenServer.call(server, {:apply, [{message, now_ms}], source}) |> hd()
  end

  def apply_sync(server, messages, remote_id) do
    GenServer.call(server, {:apply, messages, {:sync, remote_id}})
  end

  def inventory(server \\ @default_name) do
    GenServer.call(server, :inventory)
  end

  def delta(server \\ @default_name, sync_message) do
    GenServer.call(server, {:delta, sync_message})
  end

  def delta_chunk(server \\ @default_name, sync_message, cursor \\ nil, limit \\ 256) do
    GenServer.call(server, {:delta_chunk, sync_message, cursor, limit})
  end

  def available?(server \\ @default_name, manifest_id, chunk_index, now_ms) do
    GenServer.call(server, {:available?, manifest_id, chunk_index, now_ms})
  end

  def leases(server \\ @default_name, manifest_id, now_ms) do
    GenServer.call(server, {:leases, manifest_id, now_ms})
  end

  def get_manifest(server \\ @default_name, manifest_id) do
    GenServer.call(server, {:get_manifest, manifest_id})
  end

  def list_manifests(server \\ @default_name) do
    GenServer.call(server, :list_manifests)
  end

  def manifest_count(server \\ @default_name) do
    GenServer.call(server, :manifest_count)
  end

  def get_manifest_meta(server \\ @default_name, manifest_id) do
    GenServer.call(server, {:get_manifest_meta, manifest_id})
  end

  def list_manifest_summaries(server \\ @default_name) do
    GenServer.call(server, :list_manifest_summaries)
  end

  def list_active_manifest_summaries(server \\ @default_name, engine_version) do
    GenServer.call(server, {:list_active_manifest_summaries, engine_version})
  end

  def active_leases(server \\ @default_name, now_ms) do
    GenServer.call(server, {:active_leases, now_ms})
  end

  def next_lease_expiry(server \\ @default_name, engine_version, model_ready_ids, now_ms) do
    GenServer.call(server, {:next_lease_expiry, engine_version, model_ready_ids, now_ms})
  end

  def find_available_chunk(
        server \\ @default_name,
        manifest_id,
        busy_indices,
        retry_map,
        grace_elapsed?,
        rank,
        peers,
        now_ms
      ) do
    GenServer.call(
      server,
      {:find_available_chunk, manifest_id, busy_indices, retry_map, grace_elapsed?, rank, peers,
       now_ms}
    )
  end

  def obsolete_blobs(
        server \\ @default_name,
        trained_rounds,
        model_retention_rounds \\ 3,
        offered_blobs \\ nil
      ) do
    GenServer.call(
      server,
      {:obsolete_blobs, trained_rounds, model_retention_rounds, offered_blobs}
    )
  end

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    results_tab = :ets.new(:spire_swarm_replica_results, [:set, :protected])

    state = %{
      authority: Keyword.get(opts, :authority),
      engine_version: Keyword.get(opts, :engine_version, EngineVersion.version()),
      manifests: %{},
      gradient_batches: %{},
      results_tab: results_tab,
      emit: Keyword.get(opts, :emit, fn _ -> :ok end)
    }

    {:ok, state}
  end

  @impl true
  def handle_call({:configure, authority, engine_version}, _from, state) do
    state = Enum.reduce(Map.keys(state.gradient_batches), state, &drop_gradient_batch(&2, &1))
    :ets.delete_all_objects(state.results_tab)

    next = %{
      state
      | authority: authority,
        engine_version: engine_version,
        manifests: %{}
    }

    {:reply, :ok, next}
  end

  def handle_call({:expire_gradient_batch, id}, _from, state) do
    {:reply, :ok, drop_gradient_batch(state, id)}
  end

  def handle_call({:apply, messages, source}, _from, state) do
    {replies, {next, changes}} =
      Enum.map_reduce(messages, {state, []}, fn {message, now_ms}, {current, changes} ->
        case do_apply(current, message, now_ms) do
          {:ok, outcome, updated} ->
            if outcome == :applied and message["type"] == "gradient_batch" and source != "learner" do
              state.emit.(%{"event" => "gradient_batch_ready", "manifest_id" => message["id"]})
            end

            change =
              if not Map.has_key?(
                   updated.gradient_batches,
                   message["manifest_id"] || message["id"]
                 ) and
                   (outcome != :duplicate or source in ["live", "scheduler"]) do
                project_change(current, updated, outcome, message, now_ms)
              end

            {{:ok, outcome}, {updated, if(change, do: [change | changes], else: changes)}}

          {:error, reason} ->
            {{:error, reason}, {current, changes}}
        end
      end)

    if changes != [] do
      payload = %{"event" => "replica_changes", "changes" => Enum.reverse(changes)}

      event =
        case source do
          {:sync, remote_id} ->
            Map.merge(payload, %{"source" => "sync", "remote_id" => remote_id})

          source ->
            Map.put(payload, "source", source)
        end

      state.emit.(event)
    end

    {:reply, replies, next}
  end

  def handle_call(:inventory, _from, state) do
    {:reply, build_inventory(state.manifests, state.results_tab), state}
  end

  def handle_call({:delta, sync_message}, _from, state) do
    {:reply, build_delta(state.manifests, state.results_tab, sync_message), state}
  end

  def handle_call({:delta_chunk, sync_message, cursor, limit}, _from, state) do
    {:reply, build_delta_chunk(state.manifests, state.results_tab, sync_message, cursor, limit),
     state}
  end

  def handle_call({:available?, manifest_id, chunk_index, now_ms}, _from, state) do
    available =
      case work_entry(state, manifest_id) do
        %Entry{} = entry ->
          chunk_available?(entry, state.results_tab, manifest_id, chunk_index, now_ms)

        nil ->
          false
      end

    {:reply, available, state}
  end

  def handle_call({:leases, manifest_id, now_ms}, _from, state) do
    active =
      case work_entry(state, manifest_id) do
        %Entry{} = entry ->
          entry.leases
          |> Map.values()
          |> Enum.filter(fn %{"expires_at" => expires_at} -> expires_at > now_ms end)

        nil ->
          []
      end

    {:reply, active, state}
  end

  def handle_call({:get_manifest, manifest_id}, _from, state) do
    reply =
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} -> hydrate_entry(entry, state.results_tab, manifest_id)
        :error -> nil
      end

    {:reply, reply, state}
  end

  def handle_call(:list_manifests, _from, state) do
    entries =
      for {id, entry} <- state.manifests do
        hydrate_entry(entry, state.results_tab, id)
      end

    {:reply, entries, state}
  end

  def handle_call(:manifest_count, _from, state) do
    {:reply, map_size(state.manifests), state}
  end

  def handle_call({:get_manifest_meta, manifest_id}, _from, state) do
    reply =
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} -> summarize_entry(entry)
        :error -> nil
      end

    {:reply, reply, state}
  end

  def handle_call(:list_manifest_summaries, _from, state) do
    summaries =
      for {_id, entry} <- state.manifests do
        summarize_entry(entry)
      end

    {:reply, summaries, state}
  end

  def handle_call({:list_active_manifest_summaries, engine_version}, _from, state) do
    summaries =
      for entry <- work_entries(state),
          entry.lifecycle["status"] in ["active", "paused"],
          entry.manifest["engine_version"] == engine_version,
          entry.result_count < entry.manifest["chunk_count"] or
            MapSet.size(entry.reissue_chunks) > 0 do
        summarize_entry(entry)
      end

    {:reply, summaries, state}
  end

  def handle_call({:active_leases, now_ms}, _from, state) do
    active =
      for {_id, entry} <- state.manifests,
          entry.lifecycle["status"] == "active",
          {_idx, %{"expires_at" => expires_at} = lease} <- entry.leases,
          expires_at > now_ms do
        lease
      end

    {:reply, active, state}
  end

  def handle_call({:next_lease_expiry, engine_version, model_ready_ids, now_ms}, _from, state) do
    next_expiry =
      Enum.reduce(work_entries(state), nil, fn entry, best ->
        id = entry.manifest["id"]

        if entry.lifecycle["status"] == "active" and
             entry.manifest["engine_version"] == engine_version and
             Map.has_key?(model_ready_ids, id) and
             (entry.result_count < entry.manifest["chunk_count"] or
                MapSet.size(entry.reissue_chunks) > 0) do
          Enum.reduce(entry.leases, best, fn {_idx, %{"expires_at" => exp}}, acc ->
            if exp > now_ms and (acc == nil or exp < acc), do: exp, else: acc
          end)
        else
          best
        end
      end)

    {:reply, next_expiry, state}
  end

  def handle_call(
        {:find_available_chunk, manifest_id, busy_indices, retry_map, grace_elapsed?, rank, peers,
         now_ms},
        _from,
        state
      ) do
    reply =
      case work_entry(state, manifest_id) do
        %Entry{} = entry ->
          chunk_count = entry.manifest["chunk_count"]

          Enum.reduce_while(0..(chunk_count - 1), nil, fn index, fallback ->
            retry_at = Map.get(retry_map, index)

            cond do
              MapSet.member?(busy_indices, index) ->
                {:cont, fallback}

              is_integer(retry_at) and retry_at > now_ms ->
                {:cont, fallback}

              not chunk_available?(entry, state.results_tab, manifest_id, index, now_ms) ->
                {:cont, fallback}

              rem(index, peers) == rank ->
                {:halt, {:preferred, index}}

              grace_elapsed? and fallback == nil ->
                {:cont, {:fallback, index}}

              true ->
                {:cont, fallback}
            end
          end)

        nil ->
          nil
      end

    {:reply, reply, state}
  end

  def handle_call(
        {:obsolete_blobs, trained_rounds, model_retention_rounds, offered_blobs},
        _from,
        state
      ) do
    obsolete =
      compute_obsolete_blobs(
        state.manifests,
        state.results_tab,
        trained_rounds,
        model_retention_rounds,
        offered_blobs
      )

    {:reply, obsolete, state}
  end

  @impl true
  def handle_info({:timeout, timer, {:expire_gradient_batch, id}}, state) do
    case state.gradient_batches[id] do
      %Entry{expiry_timer: ^timer} -> {:noreply, drop_gradient_batch(state, id)}
      _ -> {:noreply, state}
    end
  end

  # Project only the fields changed by an accepted transition. Results stay in ETS.
  defp project_change(_prior, _next, :duplicate, %{"type" => "result"} = message, now_ms),
    do: %{"message" => message, "duplicate" => true, "received_at" => now_ms}

  defp project_change(prior, next, outcome, message, now_ms)
       when outcome in [:applied, :reissued] do
    id = message["manifest_id"] || message["id"]
    previous = Map.get(prior.manifests, id, %Entry{})
    entry = Map.fetch!(next.manifests, id)

    change = %{"message" => message, "received_at" => now_ms}

    change =
      if entry.lifecycle != previous.lifecycle,
        do: Map.put(change, "lifecycle", entry.lifecycle),
        else: change

    change =
      if entry.leases != previous.leases do
        leases = Enum.filter(Map.values(entry.leases), &(&1["expires_at"] > now_ms))
        Map.put(change, "leases", leases)
      else
        change
      end

    change =
      if entry.reissue_chunks != previous.reissue_chunks,
        do: Map.put(change, "reissue_chunks", Enum.sort(entry.reissue_chunks)),
        else: change

    if message["type"] == "result",
      do: Map.put(change, "all_results", entry.result_count == entry.manifest["chunk_count"]),
      else: change
  end

  defp project_change(_prior, _next, _outcome, _message, _now_ms), do: nil

  # --- State transitions ---

  defp do_apply(%{authority: nil}, _message, _now_ms), do: {:error, :no_authority}

  defp do_apply(state, message, now_ms) do
    with {:ok, valid} <- Protocol.validate(message) do
      case valid["type"] do
        "manifest" -> apply_manifest(state, valid)
        "lifecycle" -> apply_lifecycle(state, valid)
        "claim" -> apply_claim(state, valid, now_ms)
        "result" -> apply_result(state, valid)
        "gradient_batch" -> apply_gradient_batch(state, valid, now_ms)
        "gradient_result" -> apply_gradient_result(state, valid, now_ms)
        "training" -> apply_training(state, valid)
        _ -> {:error, :invalid_message}
      end
    end
  end

  defp apply_manifest(state, manifest) do
    cond do
      manifest["engine_version"] != state.engine_version ->
        {:error, :engine_version_mismatch}

      true ->
        with :ok <- Protocol.verify_admin(manifest, state.authority) do
          id = manifest["id"]

          case Map.fetch(state.manifests, id) do
            {:ok, existing} ->
              if Protocol.same_manifest?(existing.manifest, manifest) do
                {:ok, :duplicate, state}
              else
                {:error, :manifest_conflict}
              end

            :error ->
              entry = %Entry{
                manifest: manifest,
                lifecycle: %{"status" => "active", "revision" => 0}
              }

              {:ok, :applied, put_in(state.manifests[id], entry)}
          end
        end
    end
  end

  defp apply_lifecycle(state, lifecycle) do
    id = lifecycle["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        reissue = Map.get(lifecycle, "reissue_chunks", [])

        cond do
          Enum.any?(reissue, &(&1 >= entry.manifest["chunk_count"])) ->
            {:error, :invalid_chunk}

          true ->
            with :ok <- Protocol.verify_admin(lifecycle, state.authority) do
              if lifecycle["revision"] <= entry.lifecycle["revision"] do
                {:ok, :duplicate, state}
              else
                leases = if lifecycle["status"] == "active", do: entry.leases, else: %{}

                reissue_chunks =
                  if entry.training == nil, do: MapSet.new(reissue), else: MapSet.new()

                updated = %{
                  entry
                  | lifecycle: lifecycle,
                    leases: leases,
                    reissue_chunks: reissue_chunks
                }

                next = put_in(state.manifests[id], updated)
                {:ok, :applied, expire_parent_batches(next, id)}
              end
            end
        end
    end
  end

  defp apply_claim(state, claim, now_ms) do
    id = claim["manifest_id"]

    case work_entry(state, id) do
      nil ->
        {:ok, :ignored, state}

      %Entry{} = entry ->
        index = claim["chunk_index"]

        cond do
          index >= entry.manifest["chunk_count"] ->
            {:error, :invalid_chunk}

          entry.lifecycle["status"] != "active" or
              (:ets.member(state.results_tab, {id, index}) and
                 not MapSet.member?(entry.reissue_chunks, index)) ->
            {:ok, :duplicate, state}

          true ->
            expires_at = now_ms + claim["ttl_ms"]
            prior = entry.leases[index]
            prior_expires_at = prior && prior["expires_at"]

            if is_integer(prior_expires_at) and
                 (expires_at <= prior_expires_at or
                    (entry.manifest["phase"] == "gradient" and now_ms < prior_expires_at and
                       claim["peer_id"] != prior["peer_id"])) do
              {:ok, :duplicate, state}
            else
              lease = Map.put(claim, "expires_at", expires_at)

              pruned_leases =
                if map_size(entry.leases) >= 16 do
                  Map.filter(entry.leases, fn {_idx, %{"expires_at" => exp}} -> exp > now_ms end)
                else
                  entry.leases
                end

              updated = %{entry | leases: Map.put(pruned_leases, index, lease)}
              {:ok, :applied, put_work_entry(state, id, updated)}
            end
        end
    end
  end

  defp apply_result(state, result) do
    id = result["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        index = result["chunk_index"]
        revision = Map.get(result, "reissue_revision", 0)
        current_revision = entry.lifecycle["revision"]

        cond do
          index >= entry.manifest["chunk_count"] ->
            {:error, :invalid_chunk}

          revision > current_revision or
              (revision > 0 and revision == current_revision and
                 index not in Map.get(entry.lifecycle, "reissue_chunks", [])) ->
            {:ok, :ignored, state}

          true ->
            case :ets.lookup(state.results_tab, {id, index}) do
              [{_, prior}] ->
                cond do
                  prior["digest"] != result["digest"] ->
                    {:error, :digest_conflict}

                  not Protocol.same_summary?(prior["summary"], result["summary"]) ->
                    {:error, :summary_conflict}

                  revision == current_revision and MapSet.member?(entry.reissue_chunks, index) ->
                    store_result(state, entry, result, :reissued)

                  true ->
                    {:ok, :duplicate, state}
                end

              [] ->
                # Catch-up can carry a result from before the latest signed lifecycle.
                store_result(
                  state,
                  %{entry | result_count: entry.result_count + 1},
                  result,
                  :applied
                )
            end
        end
    end
  end

  defp store_result(state, entry, result, outcome) do
    id = result["manifest_id"]
    index = result["chunk_index"]
    :ets.insert(state.results_tab, {{id, index}, result})

    reissue_chunks =
      if result["reissue_revision"] == entry.lifecycle["revision"],
        do: MapSet.delete(entry.reissue_chunks, index),
        else: entry.reissue_chunks

    leases =
      cond do
        entry.result_count == entry.manifest["chunk_count"] and MapSet.size(reissue_chunks) == 0 ->
          %{}

        MapSet.member?(reissue_chunks, index) ->
          entry.leases

        true ->
          Map.delete(entry.leases, index)
      end

    updated = %{entry | reissue_chunks: reissue_chunks, leases: leases}
    {:ok, outcome, put_work_entry(state, id, updated)}
  end

  defp apply_gradient_batch(state, batch, now_ms) do
    id = batch["id"]
    ttl_ms = batch["ttl_ms"]
    expires_at = now_ms + ttl_ms

    with :ok <- Protocol.verify_admin(batch, state.authority),
         false <- Map.has_key?(state.gradient_batches, id),
         %Entry{} = parent <- gradient_parent(state, batch) do
      manifest =
        Map.merge(batch, %{
          "series_id" => parent.manifest["series_id"],
          "engine_version" => parent.manifest["engine_version"],
          "phase" => "gradient",
          "expires_at" => expires_at,
          "chunk_count" => 1
        })

      timer = :erlang.start_timer(ttl_ms, self(), {:expire_gradient_batch, id})
      entry = %Entry{manifest: manifest, lifecycle: parent.lifecycle, expiry_timer: timer}
      {:ok, :applied, put_in(state.gradient_batches[id], entry)}
    else
      {:error, reason} -> {:error, reason}
      _ -> {:ok, :ignored, state}
    end
  end

  defp expire_parent_batches(state, parent_id) do
    Enum.reduce(state.gradient_batches, state, fn
      {id, %Entry{manifest: %{"parent_id" => ^parent_id}}}, acc -> drop_gradient_batch(acc, id)
      _, acc -> acc
    end)
  end

  defp drop_gradient_batch(state, id) do
    case Map.pop(state.gradient_batches, id) do
      {nil, _} ->
        state

      {%Entry{expiry_timer: timer}, remaining} ->
        Process.cancel_timer(timer)
        :ets.delete(state.results_tab, {id, 0})
        state.emit.(%{"event" => "gradient_batch_expired", "manifest_id" => id})
        %{state | gradient_batches: remaining}
    end
  end

  defp apply_gradient_result(state, result, now_ms) do
    id = result["manifest_id"]
    peer = result["peer_id"]

    case work_entry(state, id) do
      %Entry{
        manifest: %{"phase" => "gradient", "expires_at" => deadline},
        result_count: 0,
        leases: %{0 => %{"peer_id" => ^peer, "expires_at" => expiry}}
      } = entry
      when now_ms < deadline and now_ms < expiry ->
        outcome = store_result(state, %{entry | result_count: 1}, result, :applied)

        state.emit.(%{
          "event" => "gradient_result_ready",
          "manifest_id" => id,
          "digest" => result["digest"]
        })

        outcome

      _ ->
        {:ok, :ignored, state}
    end
  end

  defp gradient_parent(state, %{"parent_id" => id, "parent_revision" => revision}) do
    case state.manifests[id] do
      %Entry{
        manifest: %{"phase" => "train", "chunk_count" => count},
        lifecycle: %{"status" => "active", "revision" => ^revision},
        training: nil,
        result_count: result_count,
        reissue_chunks: reissues
      } = parent
      when result_count == count ->
        if MapSet.size(reissues) == 0, do: parent

      _ ->
        nil
    end
  end

  defp work_entries(state), do: Map.values(state.manifests) ++ Map.values(state.gradient_batches)

  defp work_entry(state, id), do: state.gradient_batches[id] || state.manifests[id]

  defp put_work_entry(state, id, %Entry{manifest: %{"phase" => "gradient"}} = entry),
    do: put_in(state.gradient_batches[id], entry)

  defp put_work_entry(state, id, entry), do: put_in(state.manifests[id], entry)

  defp apply_training(state, report) do
    id = report["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        with :ok <- Protocol.verify_admin(report, state.authority) do
          cond do
            entry.manifest["phase"] != "train" ->
              {:error, :unexpected_training_report}

            entry.training != nil ->
              if entry.training["signature"] == report["signature"] do
                {:ok, :duplicate, state}
              else
                {:error, :conflicting_training_report}
              end

            true ->
              updated = %{entry | training: report, reissue_chunks: MapSet.new(), leases: %{}}
              next = put_in(state.manifests[id], updated)
              {:ok, :applied, expire_parent_batches(next, id)}
          end
        end
    end
  end

  # --- Anti-entropy inventory & delta ---

  defp build_inventory(manifests, results_tab) do
    entries =
      Map.new(manifests, fn {id, entry} ->
        chunk_count = entry.manifest["chunk_count"]

        completed_indices =
          if entry.result_count == 0 do
            []
          else
            for idx <- 0..(chunk_count - 1),
                not MapSet.member?(entry.reissue_chunks, idx),
                :ets.member(results_tab, {id, idx}),
                do: idx
          end

        completed = Protocol.encode_completed_bitset(chunk_count, completed_indices)

        {id,
         %{
           "status" => entry.lifecycle["status"],
           "revision" => entry.lifecycle["revision"],
           "trained" => entry.training != nil,
           "completed" => completed
         }}
      end)

    {:ok, sync} = Protocol.wire_message("sync", %{"manifests" => entries})
    sync
  end

  defp build_delta(manifests, results_tab, sync_message) do
    with {:ok, %{"type" => "sync", "manifests" => remote}} <- Protocol.validate(sync_message) do
      messages =
        manifests
        |> Enum.sort_by(fn {id, _} -> id end)
        |> Enum.flat_map(fn {id, entry} ->
          known = Map.get(remote, id)
          known_rev = if known, do: known["revision"], else: 0
          known_trained = if known, do: known["trained"], else: false
          chunk_count = entry.manifest["chunk_count"]

          missing_results =
            if entry.result_count == 0 do
              []
            else
              for idx <- 0..(chunk_count - 1),
                  result = missing_result(results_tab, id, idx, known) do
                result
              end
            end

          []
          |> maybe_append(known == nil, entry.manifest)
          |> maybe_append(entry.lifecycle["revision"] > known_rev, entry.lifecycle)
          |> Kernel.++(missing_results)
          |> maybe_append(entry.training != nil and not known_trained, entry.training)
        end)

      {:ok, messages}
    else
      {:ok, _other} -> {:error, :invalid_message}
      {:error, reason} -> {:error, reason}
    end
  end

  defp maybe_append(list, true, item), do: list ++ [item]
  defp maybe_append(list, false, _item), do: list

  defp build_delta_chunk(manifests, results_tab, sync_message, cursor, limit)
       when is_integer(limit) and limit > 0 do
    with {:ok, %{"type" => "sync", "manifests" => remote}} <- Protocol.validate(sync_message) do
      sorted_ids = manifests |> Map.keys() |> Enum.sort()

      {messages_rev, next_cursor} =
        collect_delta_chunk(sorted_ids, manifests, results_tab, remote, cursor, limit, [])

      {:ok, Enum.reverse(messages_rev), next_cursor}
    else
      {:ok, _other} -> {:error, :invalid_message}
      {:error, reason} -> {:error, reason}
    end
  end

  defp collect_delta_chunk([], _manifests, _results_tab, _remote, _cursor, _rem, acc),
    do: {acc, nil}

  defp collect_delta_chunk([id | _], _manifests, _results_tab, _remote, cursor, 0, acc) do
    next = cursor || {id, :manifest, 0}
    {acc, next}
  end

  defp collect_delta_chunk([id | rest], manifests, results_tab, remote, nil, remaining, acc) do
    collect_manifest_delta(
      id,
      rest,
      manifests,
      results_tab,
      remote,
      :manifest,
      0,
      remaining,
      acc
    )
  end

  defp collect_delta_chunk(
         [id | rest],
         manifests,
         results_tab,
         remote,
         {target_id, stage, idx},
         remaining,
         acc
       ) do
    cond do
      id < target_id ->
        collect_delta_chunk(
          rest,
          manifests,
          results_tab,
          remote,
          {target_id, stage, idx},
          remaining,
          acc
        )

      id == target_id ->
        collect_manifest_delta(
          id,
          rest,
          manifests,
          results_tab,
          remote,
          stage,
          idx,
          remaining,
          acc
        )

      true ->
        collect_manifest_delta(
          id,
          rest,
          manifests,
          results_tab,
          remote,
          :manifest,
          0,
          remaining,
          acc
        )
    end
  end

  defp collect_manifest_delta(
         id,
         rest,
         manifests,
         results_tab,
         remote,
         stage,
         start_idx,
         remaining,
         acc
       ) do
    entry = Map.fetch!(manifests, id)
    known = Map.get(remote, id)
    known_rev = if known, do: known["revision"], else: 0
    known_trained = if known, do: known["trained"], else: false

    {acc, remaining, next_stage} =
      if stage == :manifest and known == nil do
        if remaining > 0 do
          {[entry.manifest | acc], remaining - 1, :lifecycle}
        else
          {acc, 0, {:halt, {id, :manifest, 0}}}
        end
      else
        {acc, remaining, if(stage == :manifest, do: :lifecycle, else: stage)}
      end

    {acc, remaining, next_stage} =
      case next_stage do
        {:halt, _} = halt ->
          {acc, remaining, halt}

        :lifecycle ->
          if entry.lifecycle["revision"] > known_rev do
            if remaining > 0 do
              {[entry.lifecycle | acc], remaining - 1, :results}
            else
              {acc, 0, {:halt, {id, :lifecycle, 0}}}
            end
          else
            {acc, remaining, :results}
          end

        other ->
          {acc, remaining, other}
      end

    {acc, remaining, next_stage} =
      case next_stage do
        {:halt, _} = halt ->
          {acc, remaining, halt}

        :results ->
          chunk_count = entry.manifest["chunk_count"]

          if entry.result_count == 0 do
            {acc, remaining, :training}
          else
            collect_manifest_results(
              id,
              results_tab,
              known,
              start_idx,
              chunk_count,
              remaining,
              acc
            )
          end

        other ->
          {acc, remaining, other}
      end

    case next_stage do
      {:halt, cursor} ->
        {acc, cursor}

      :training ->
        if entry.training != nil and not known_trained do
          if remaining > 0 do
            collect_delta_chunk(rest, manifests, results_tab, remote, nil, remaining - 1, [
              entry.training | acc
            ])
          else
            {acc, {id, :training, 0}}
          end
        else
          collect_delta_chunk(rest, manifests, results_tab, remote, nil, remaining, acc)
        end
    end
  end

  defp collect_manifest_results(
         _id,
         _results_tab,
         _known,
         idx,
         chunk_count,
         remaining,
         acc
       )
       when idx >= chunk_count do
    {acc, remaining, :training}
  end

  defp collect_manifest_results(
         id,
         results_tab,
         known,
         idx,
         chunk_count,
         remaining,
         acc
       ) do
    case missing_result(results_tab, id, idx, known) do
      nil ->
        collect_manifest_results(id, results_tab, known, idx + 1, chunk_count, remaining, acc)

      result when remaining > 0 ->
        collect_manifest_results(id, results_tab, known, idx + 1, chunk_count, remaining - 1, [
          result | acc
        ])

      _result ->
        {acc, 0, {:halt, {id, :results, idx}}}
    end
  end

  defp missing_result(results_tab, id, index, known) do
    case :ets.lookup(results_tab, {id, index}) do
      [{_, result}] ->
        if not Protocol.chunk_completed?(known["completed"], index) or
             Map.get(result, "reissue_revision", 0) > known["revision"],
           do: result

      [] ->
        nil
    end
  end

  defp hydrate_entry(%Entry{} = entry, results_tab, id) do
    chunk_count = entry.manifest["chunk_count"]

    results =
      if entry.result_count == 0 do
        %{}
      else
        for idx <- 0..(chunk_count - 1),
            {{^id, ^idx}, result} <- :ets.lookup(results_tab, {id, idx}),
            into: %{} do
          {idx, result}
        end
      end

    %{entry | results: results}
  end

  defp summarize_entry(%Entry{} = entry) do
    %{
      manifest: entry.manifest,
      lifecycle: entry.lifecycle,
      training: entry.training,
      result_count: entry.result_count,
      reissue_count: MapSet.size(entry.reissue_chunks)
    }
  end

  defp chunk_available?(%Entry{} = entry, results_tab, manifest_id, chunk_index, now_ms) do
    needs_work? =
      not :ets.member(results_tab, {manifest_id, chunk_index}) or
        MapSet.member?(entry.reissue_chunks, chunk_index)

    needs_work? and
      case Map.fetch(entry.leases, chunk_index) do
        {:ok, %{"expires_at" => expires_at}} -> expires_at <= now_ms
        :error -> true
      end
  end

  defp compute_obsolete_blobs(
         manifests,
         results_tab,
         trained_rounds,
         model_retention_rounds,
         offered_blobs
       ) do
    track? = fn digest -> offered_blobs == nil or MapSet.member?(offered_blobs, digest) end

    {keep, obsolete} =
      Enum.reduce(manifests, {MapSet.new(), MapSet.new()}, fn {id, entry}, {keep, obsolete} ->
        manifest = entry.manifest
        chunk_count = manifest["chunk_count"]
        done? = entry.result_count >= chunk_count
        latest = Map.get(trained_rounds, manifest["series_id"], 0)
        final? = manifest["eval_panel"] == "final"
        keep_exp? = final? or manifest["round"] > latest - manifest["tactical_replay_rounds"]

        {keep, obsolete} =
          if entry.result_count == 0 do
            {keep, obsolete}
          else
            Enum.reduce(0..(chunk_count - 1), {keep, obsolete}, fn idx, {k, o} ->
              case :ets.lookup(results_tab, {id, idx}) do
                [{{^id, ^idx}, %{"digest" => digest}}] ->
                  if track?.(digest) do
                    if keep_exp?, do: {MapSet.put(k, digest), o}, else: {k, MapSet.put(o, digest)}
                  else
                    {k, o}
                  end

                [] ->
                  {k, o}
              end
            end)
          end

        keep_model? = final? or manifest["round"] > latest - model_retention_rounds
        model_rev = manifest["model_revision"]

        {keep, obsolete} =
          if track?.(model_rev) do
            if keep_model? or not done?,
              do: {MapSet.put(keep, model_rev), obsolete},
              else: {keep, MapSet.put(obsolete, model_rev)}
          else
            {keep, obsolete}
          end

        case entry.training do
          nil ->
            {keep, obsolete}

          training ->
            t_model = training["model_revision"]
            t_analytics = training["analytics_revision"]

            {keep, obsolete} =
              if track?.(t_model) do
                if keep_model?,
                  do: {MapSet.put(keep, t_model), obsolete},
                  else: {keep, MapSet.put(obsolete, t_model)}
              else
                {keep, obsolete}
              end

            keep = if track?.(t_analytics), do: MapSet.put(keep, t_analytics), else: keep
            {keep, obsolete}
        end
      end)

    obsolete
    |> MapSet.difference(keep)
    |> MapSet.to_list()
    |> Enum.sort()
  end
end
