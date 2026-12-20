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
    defstruct [:manifest, :lifecycle, :training, leases: %{}, results: %{}]
  end

  @default_name :spire_swarm_replica

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    GenServer.start_link(__MODULE__, init_opts, name: name)
  end

  def configure(server \\ @default_name, authority, engine_version \\ EngineVersion.version()) do
    GenServer.call(server, {:configure, authority, engine_version})
  end

  def apply_message(
        server \\ @default_name,
        message,
        now_ms \\ System.system_time(:millisecond)
      ) do
    GenServer.call(server, {:apply_message, message, now_ms})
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

  def obsolete_blobs(server \\ @default_name, trained_rounds, model_retention_rounds \\ 3) do
    GenServer.call(server, {:obsolete_blobs, trained_rounds, model_retention_rounds})
  end

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 20)

    state = %{
      authority: Keyword.get(opts, :authority),
      engine_version: Keyword.get(opts, :engine_version, EngineVersion.version()),
      manifests: %{}
    }

    {:ok, state}
  end

  @impl true
  def handle_call({:configure, authority, engine_version}, _from, _state) do
    state = %{
      authority: authority,
      engine_version: engine_version,
      manifests: %{}
    }

    {:reply, :ok, state}
  end

  def handle_call({:apply_message, message, now_ms}, _from, state) do
    case do_apply(state, message, now_ms) do
      {:ok, outcome, next_state} -> {:reply, {:ok, outcome}, next_state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:inventory, _from, state) do
    {:reply, build_inventory(state.manifests), state}
  end

  def handle_call({:delta, sync_message}, _from, state) do
    {:reply, build_delta(state.manifests, sync_message), state}
  end

  def handle_call({:delta_chunk, sync_message, cursor, limit}, _from, state) do
    {:reply, build_delta_chunk(state.manifests, sync_message, cursor, limit), state}
  end

  def handle_call({:available?, manifest_id, chunk_index, now_ms}, _from, state) do
    available =
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} ->
          not Map.has_key?(entry.results, chunk_index) and
            case Map.fetch(entry.leases, chunk_index) do
              {:ok, %{"expires_at" => expires_at}} -> expires_at <= now_ms
              :error -> true
            end

        :error ->
          false
      end

    {:reply, available, state}
  end

  def handle_call({:leases, manifest_id, now_ms}, _from, state) do
    active =
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} ->
          entry.leases
          |> Map.values()
          |> Enum.filter(fn %{"expires_at" => expires_at} -> expires_at > now_ms end)

        :error ->
          []
      end

    {:reply, active, state}
  end

  def handle_call({:get_manifest, manifest_id}, _from, state) do
    {:reply, Map.get(state.manifests, manifest_id), state}
  end

  def handle_call(:list_manifests, _from, state) do
    {:reply, Map.values(state.manifests), state}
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
      Enum.reduce(state.manifests, nil, fn {id, entry}, best ->
        if entry.lifecycle["status"] == "active" and
             entry.manifest["engine_version"] == engine_version and
             Map.has_key?(model_ready_ids, id) and
             map_size(entry.results) < entry.manifest["chunk_count"] do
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
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} ->
          chunk_count = entry.manifest["chunk_count"]

          Enum.reduce_while(0..(chunk_count - 1), nil, fn index, fallback ->
            retry_at = Map.get(retry_map, index)

            cond do
              MapSet.member?(busy_indices, index) ->
                {:cont, fallback}

              is_integer(retry_at) and retry_at > now_ms ->
                {:cont, fallback}

              not chunk_available?(entry, index, now_ms) ->
                {:cont, fallback}

              rem(index, peers) == rank ->
                {:halt, {:preferred, index}}

              grace_elapsed? and fallback == nil ->
                {:cont, {:fallback, index}}

              true ->
                {:cont, fallback}
            end
          end)

        :error ->
          nil
      end

    {:reply, reply, state}
  end

  def handle_call({:obsolete_blobs, trained_rounds, model_retention_rounds}, _from, state) do
    obsolete =
      compute_obsolete_blobs(Map.values(state.manifests), trained_rounds, model_retention_rounds)

    {:reply, obsolete, state}
  end

  # --- State transitions ---

  defp do_apply(%{authority: nil}, _message, _now_ms), do: {:error, :no_authority}

  defp do_apply(state, message, now_ms) do
    with {:ok, valid} <- Protocol.validate(message) do
      case valid["type"] do
        "manifest" -> apply_manifest(state, valid)
        "lifecycle" -> apply_lifecycle(state, valid)
        "claim" -> apply_claim(state, valid, now_ms)
        "result" -> apply_result(state, valid)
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
        with :ok <- Protocol.verify_admin(lifecycle, state.authority) do
          if lifecycle["revision"] <= entry.lifecycle["revision"] do
            {:ok, :duplicate, state}
          else
            leases = if lifecycle["status"] == "active", do: entry.leases, else: %{}
            updated = %{entry | lifecycle: lifecycle, leases: leases}
            {:ok, :applied, put_in(state.manifests[id], updated)}
          end
        end
    end
  end

  defp apply_claim(state, claim, now_ms) do
    id = claim["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        index = claim["chunk_index"]

        cond do
          index >= entry.manifest["chunk_count"] ->
            {:error, :invalid_chunk}

          entry.lifecycle["status"] != "active" or Map.has_key?(entry.results, index) ->
            {:ok, :duplicate, state}

          true ->
            expires_at = now_ms + claim["ttl_ms"]
            prior_expires_at = get_in(entry.leases, [index, "expires_at"])

            if is_integer(prior_expires_at) and expires_at <= prior_expires_at do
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
              {:ok, :applied, put_in(state.manifests[id], updated)}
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

        if index >= entry.manifest["chunk_count"] do
          {:error, :invalid_chunk}
        else
          case Map.fetch(entry.results, index) do
            {:ok, prior} ->
              cond do
                prior["digest"] != result["digest"] ->
                  {:error, :digest_conflict}

                not Protocol.same_summary?(prior["summary"], result["summary"]) ->
                  {:error, :summary_conflict}

                true ->
                  {:ok, :duplicate, state}
              end

            :error ->
              next_results = Map.put(entry.results, index, result)

              next_leases =
                if map_size(next_results) >= entry.manifest["chunk_count"] do
                  %{}
                else
                  Map.delete(entry.leases, index)
                end

              updated = %{
                entry
                | results: next_results,
                  leases: next_leases
              }

              {:ok, :applied, put_in(state.manifests[id], updated)}
          end
        end
    end
  end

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
              updated = %{entry | training: report}
              {:ok, :applied, put_in(state.manifests[id], updated)}
          end
        end
    end
  end

  # --- Anti-entropy inventory & delta ---

  defp build_inventory(manifests) do
    entries =
      Map.new(manifests, fn {id, entry} ->
        completed =
          Protocol.encode_completed_bitset(
            entry.manifest["chunk_count"],
            Map.keys(entry.results)
          )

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

  defp build_delta(manifests, sync_message) do
    with {:ok, %{"type" => "sync", "manifests" => remote}} <- Protocol.validate(sync_message) do
      messages =
        manifests
        |> Enum.sort_by(fn {id, _} -> id end)
        |> Enum.flat_map(fn {id, entry} ->
          known = Map.get(remote, id)
          known_rev = if known, do: known["revision"], else: 0
          known_completed = if known, do: known["completed"], else: nil
          known_trained = if known, do: known["trained"], else: false

          []
          |> maybe_append(known == nil, entry.manifest)
          |> maybe_append(entry.lifecycle["revision"] > known_rev, entry.lifecycle)
          |> Kernel.++(
            entry.results
            |> Enum.sort_by(fn {idx, _} -> idx end)
            |> Enum.reject(fn {idx, _} -> Protocol.chunk_completed?(known_completed, idx) end)
            |> Enum.map(fn {_idx, result} -> result end)
          )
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

  defp build_delta_chunk(manifests, sync_message, cursor, limit)
       when is_integer(limit) and limit > 0 do
    with {:ok, %{"type" => "sync", "manifests" => remote}} <- Protocol.validate(sync_message) do
      sorted_ids = manifests |> Map.keys() |> Enum.sort()

      {messages_rev, next_cursor} =
        collect_delta_chunk(sorted_ids, manifests, remote, cursor, limit, [])

      {:ok, Enum.reverse(messages_rev), next_cursor}
    else
      {:ok, _other} -> {:error, :invalid_message}
      {:error, reason} -> {:error, reason}
    end
  end

  defp collect_delta_chunk([], _manifests, _remote, _cursor, _rem, acc), do: {acc, nil}

  defp collect_delta_chunk([id | _], _manifests, _remote, cursor, 0, acc) do
    next = cursor || {id, :manifest, 0}
    {acc, next}
  end

  defp collect_delta_chunk([id | rest], manifests, remote, nil, remaining, acc) do
    collect_manifest_delta(id, rest, manifests, remote, :manifest, 0, remaining, acc)
  end

  defp collect_delta_chunk(
         [id | rest],
         manifests,
         remote,
         {target_id, stage, idx},
         remaining,
         acc
       ) do
    cond do
      id < target_id ->
        collect_delta_chunk(rest, manifests, remote, {target_id, stage, idx}, remaining, acc)

      id == target_id ->
        collect_manifest_delta(id, rest, manifests, remote, stage, idx, remaining, acc)

      true ->
        collect_manifest_delta(id, rest, manifests, remote, :manifest, 0, remaining, acc)
    end
  end

  defp collect_manifest_delta(id, rest, manifests, remote, stage, start_idx, remaining, acc) do
    entry = Map.fetch!(manifests, id)
    known = Map.get(remote, id)
    known_rev = if known, do: known["revision"], else: 0
    known_completed = if known, do: known["completed"], else: nil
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

          collect_manifest_results(
            id,
            entry.results,
            known_completed,
            start_idx,
            chunk_count,
            remaining,
            acc
          )

        other ->
          {acc, remaining, other}
      end

    case next_stage do
      {:halt, cursor} ->
        {acc, cursor}

      :training ->
        if entry.training != nil and not known_trained do
          if remaining > 0 do
            collect_delta_chunk(rest, manifests, remote, nil, remaining - 1, [
              entry.training | acc
            ])
          else
            {acc, {id, :training, 0}}
          end
        else
          collect_delta_chunk(rest, manifests, remote, nil, remaining, acc)
        end
    end
  end

  defp collect_manifest_results(_id, _results, _known_completed, idx, chunk_count, remaining, acc)
       when idx >= chunk_count do
    {acc, remaining, :training}
  end

  defp collect_manifest_results(id, results, known_completed, idx, chunk_count, remaining, acc) do
    case Map.fetch(results, idx) do
      {:ok, result} ->
        if Protocol.chunk_completed?(known_completed, idx) do
          collect_manifest_results(
            id,
            results,
            known_completed,
            idx + 1,
            chunk_count,
            remaining,
            acc
          )
        else
          if remaining > 0 do
            collect_manifest_results(
              id,
              results,
              known_completed,
              idx + 1,
              chunk_count,
              remaining - 1,
              [result | acc]
            )
          else
            {acc, 0, {:halt, {id, :results, idx}}}
          end
        end

      :error ->
        collect_manifest_results(
          id,
          results,
          known_completed,
          idx + 1,
          chunk_count,
          remaining,
          acc
        )
    end
  end

  defp summarize_entry(%Entry{} = entry) do
    %{
      manifest: entry.manifest,
      lifecycle: entry.lifecycle,
      training: entry.training,
      result_count: map_size(entry.results)
    }
  end

  defp chunk_available?(%Entry{} = entry, chunk_index, now_ms) do
    not Map.has_key?(entry.results, chunk_index) and
      case Map.fetch(entry.leases, chunk_index) do
        {:ok, %{"expires_at" => expires_at}} -> expires_at <= now_ms
        :error -> true
      end
  end

  defp compute_obsolete_blobs(entries, trained_rounds, model_retention_rounds) do
    {keep, obsolete} =
      Enum.reduce(entries, {MapSet.new(), MapSet.new()}, fn entry, {keep, obsolete} ->
        manifest = entry.manifest
        done? = map_size(entry.results) >= manifest["chunk_count"]
        latest = Map.get(trained_rounds, manifest["series_id"], 0)
        keep_exp? = manifest["round"] > latest - manifest["tactical_replay_rounds"]

        {keep, obsolete} =
          Enum.reduce(entry.results, {keep, obsolete}, fn {_idx, %{"digest" => digest}}, {k, o} ->
            if keep_exp?, do: {MapSet.put(k, digest), o}, else: {k, MapSet.put(o, digest)}
          end)

        keep_model? = manifest["round"] > latest - model_retention_rounds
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
end
