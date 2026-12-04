defmodule SpireSwarm.Protocol do
  @moduledoc """
  Version 2 JSON messages with string keys and JavaScript-safe integers.
  Replicas merge immutable manifests and results with a grow-only completion set.
  Leases expire in Unix milliseconds and never enter the replicated join.
  """

  @version 2
  @max_lease_ms 15_000
  @max_chunks 1024
  @statuses ~w(active paused canceled)
  @max_integer 9_007_199_254_740_991
  @summary_fields ~w(count wins losses truncated hp decisions act_ii act_iii)
  @fields %{
    "hello" => ~w(peer_id runtime workers engine_version),
    "manifest" => ~w(id workload start_seed chunk_size chunk_count engine_version),
    "claim" => ~w(manifest_id chunk_index peer_id expires_at),
    "result" => ~w(manifest_id chunk_index peer_id digest summary),
    "lifecycle" => ~w(manifest_id status revision),
    "sync" => ~w(manifests),
    "sync_done" => []
  }

  defstruct [:manifest, leases: %{}, results: %{}, status: "active", revision: 0]

  def encode(message) do
    with :ok <- validate(message), do: {:ok, JSON.encode!(message)}
  end

  def decode(json) do
    case JSON.decode(json) do
      {:ok, message} ->
        with :ok <- validate(message), do: {:ok, message}

      {:error, _reason} ->
        {:error, :invalid_json}
    end
  end

  def validate(%{"protocol_version" => version}) when version !== @version,
    do: {:error, :version_mismatch}

  def validate(%{"protocol_version" => @version, "type" => type} = message)
      when is_map_key(@fields, type) do
    keys = ["protocol_version", "type" | Map.fetch!(@fields, type)]

    if map_size(message) == length(keys) and Enum.all?(keys, &Map.has_key?(message, &1)) and
         valid_fields?(type, message),
       do: :ok,
       else: {:error, :invalid_message}
  end

  def validate(_message), do: {:error, :invalid_message}

  def new(%{"type" => "manifest"} = manifest) do
    with :ok <- validate(manifest), do: {:ok, %__MODULE__{manifest: manifest}}
  end

  def claim(state, %{"type" => "claim"} = message, now_ms) do
    with :ok <- validate_chunk(state, message) do
      index = message["chunk_index"]

      cond do
        Map.has_key?(state.results, index) ->
          {:error, :completed}

        message["expires_at"] <= now_ms ->
          {:error, :expired}

        message["expires_at"] > now_ms + @max_lease_ms ->
          {:error, :invalid_expiry}

        (get_in(state.leases, [index, "expires_at"]) || 0) >= message["expires_at"] ->
          {:error, :leased}

        true ->
          {:ok, put_in(state.leases[index], message)}
      end
    end
  end

  def accept_result(state, %{"type" => "result"} = message) do
    with :ok <- validate_chunk(state, message) do
      index = message["chunk_index"]
      prior = state.results[index]

      cond do
        prior && prior["digest"] != message["digest"] ->
          {:error, :digest_conflict}

        prior && prior["summary"] != message["summary"] ->
          {:error, :summary_conflict}

        prior ->
          # Attribution converges independently of the immutable chunk contents.
          {:ok, :duplicate,
           put_in(state.results[index], Enum.min_by([prior, message], & &1["peer_id"]))}

        message["summary"]["count"] == state.manifest["chunk_size"] ->
          state = put_in(state.results[index], message)
          {:ok, :accepted, %{state | leases: Map.delete(state.leases, index)}}

        true ->
          {:error, :invalid_summary}
      end
    end
  end

  def update_lifecycle(state, %{"type" => "lifecycle"} = message) do
    with :ok <- validate(message) do
      cond do
        message["manifest_id"] != state.manifest["id"] ->
          {:error, :wrong_manifest}

        rank(message) > rank(lifecycle(state)) ->
          {:ok, %{state | status: message["status"], revision: message["revision"]}}

        true ->
          {:ok, state}
      end
    end
  end

  defp lifecycle(state) do
    %{
      "type" => "lifecycle",
      "protocol_version" => @version,
      "manifest_id" => state.manifest["id"],
      "status" => state.status,
      "revision" => state.revision
    }
  end

  defp rank(record),
    do: {record["revision"], Enum.find_index(@statuses, &(&1 == record["status"]))}

  @doc "Joins replicas keyed by manifest ID, excluding the incoming replica's leases."
  def merge(left, right) do
    Enum.reduce_while(right, {:ok, left}, fn {id, incoming}, {:ok, replica} ->
      existing = Map.get(replica, id, %__MODULE__{manifest: incoming.manifest})

      case merge_manifest(existing, incoming) do
        {:ok, merged} -> {:cont, {:ok, Map.put(replica, id, merged)}}
        error -> {:halt, error}
      end
    end)
  end

  defp merge_manifest(%{manifest: manifest} = left, %{manifest: manifest} = right) do
    {:ok, left} = update_lifecycle(left, lifecycle(right))

    Enum.reduce_while(right.results, {:ok, left}, fn {_index, message}, {:ok, state} ->
      case accept_result(state, message) do
        {:ok, _, updated} -> {:cont, {:ok, updated}}
        error -> {:halt, error}
      end
    end)
  end

  defp merge_manifest(_left, _right), do: {:error, :manifest_conflict}

  def inventory(replica) do
    manifests =
      Map.new(replica, fn {id, state} ->
        bytes = div(state.manifest["chunk_count"] + 7, 8)
        bits = Enum.reduce(Map.keys(state.results), 0, &Bitwise.bor(&2, Bitwise.bsl(1, &1)))

        {id,
         Map.merge(Map.take(lifecycle(state), ~w(status revision)), %{
           "completed" => Base.encode16(<<bits::little-size(bytes * 8)>>, case: :lower)
         })}
      end)

    %{"type" => "sync", "protocol_version" => @version, "manifests" => manifests}
  end

  def delta(replica, %{"type" => "sync", "manifests" => remote} = message) do
    with :ok <- validate(message) do
      {:ok,
       Enum.flat_map(replica, fn {id, state} ->
         known = remote[id]

         bits =
           if known,
             do:
               :binary.decode_unsigned(Base.decode16!(known["completed"], case: :lower), :little),
             else: 0

         manifests = if known, do: [], else: [state.manifest]

         statuses =
           if is_nil(known) or rank(lifecycle(state)) > rank(known),
             do: [lifecycle(state)],
             else: []

         results =
           for {index, result} <- state.results,
               Bitwise.band(bits, Bitwise.bsl(1, index)) == 0,
               do: result

         manifests ++ statuses ++ results
       end)}
    end
  end

  defp validate_chunk(state, message) do
    with :ok <- validate(message) do
      cond do
        message["manifest_id"] != state.manifest["id"] -> {:error, :wrong_manifest}
        message["chunk_index"] >= state.manifest["chunk_count"] -> {:error, :invalid_chunk}
        true -> :ok
      end
    end
  end

  defp valid_fields?("hello", message) do
    identifier?(message["peer_id"]) and identifier?(message["runtime"]) and
      positive?(message["workers"]) and identifier?(message["engine_version"])
  end

  defp valid_fields?("manifest", message) do
    identifier?(message["id"]) and message["workload"] in ["combat", "run"] and
      nonnegative?(message["start_seed"]) and positive?(message["chunk_size"]) and
      positive?(message["chunk_count"]) and message["chunk_count"] <= @max_chunks and
      identifier?(message["engine_version"]) and
      message["start_seed"] + message["chunk_size"] * message["chunk_count"] - 1 <= @max_integer
  end

  defp valid_fields?("lifecycle", message) do
    identifier?(message["manifest_id"]) and lifecycle_fields?(message)
  end

  defp valid_fields?("sync_done", _message), do: true

  defp valid_fields?("sync", %{"manifests" => manifests}) do
    is_map(manifests) and
      Enum.all?(manifests, fn {id, entry} ->
        identifier?(id) and is_map(entry) and map_size(entry) == 3 and lifecycle_fields?(entry) and
          is_binary(entry["completed"]) and
          byte_size(entry["completed"]) <= div(@max_chunks, 4) and
          entry["completed"] =~ ~r/\A(?:[0-9a-f]{2})+\z/
      end)
  end

  defp valid_fields?(type, message) do
    identifier?(message["manifest_id"]) and nonnegative?(message["chunk_index"]) and
      identifier?(message["peer_id"]) and
      case type do
        "claim" -> positive?(message["expires_at"])
        "result" -> digest?(message["digest"]) and summary?(message["summary"])
      end
  end

  defp lifecycle_fields?(message),
    do: message["status"] in @statuses and nonnegative?(message["revision"])

  defp identifier?(value), do: is_binary(value) and value =~ ~r/\A[A-Za-z0-9_.:-]{1,128}\z/
  defp digest?(value), do: is_binary(value) and value =~ ~r/\A[0-9a-f]{64}\z/
  defp nonnegative?(value), do: is_integer(value) and value in 0..@max_integer
  defp positive?(value), do: nonnegative?(value) and value > 0

  defp summary?(summary) do
    is_map(summary) and map_size(summary) == length(@summary_fields) and
      Enum.all?(@summary_fields, &nonnegative?(Map.get(summary, &1)))
  end
end
