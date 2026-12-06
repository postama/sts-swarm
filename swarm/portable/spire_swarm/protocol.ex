defmodule SpireSwarm.Protocol do
  @moduledoc """
  Version 3 JSON messages with string keys and JavaScript-safe integers.
  Replicas merge immutable manifests and results with a grow-only completion set.
  Leases expire in Unix milliseconds and never enter the replicated join.
  """

  @version 3
  @admin_types ~w(manifest lifecycle)
  @max_lease_ms 15_000
  @max_chunks 1024
  @statuses ~w(active paused canceled)
  @max_integer 9_007_199_254_740_991
  @summary_fields ~w(count wins losses truncated hp decisions act_ii act_iii)
  @campaign_summary_fields ["total_floors" | @summary_fields]
  @fields %{
    "hello" => ~w(peer_id runtime workers engine_version),
    "manifest" => ~w(id workload start_seed chunk_size chunk_count engine_version),
    "claim" => ~w(manifest_id chunk_index peer_id expires_at),
    "result" => ~w(manifest_id chunk_index peer_id digest summary),
    "lifecycle" => ~w(manifest_id status revision),
    "presence" => ~w(peer_id slot_sims_per_sec_milli),
    "sync" => ~w(manifests),
    "sync_done" => []
  }

  defstruct [
    :manifest,
    :authority,
    :lifecycle,
    leases: %{},
    results: %{},
    status: "active",
    revision: 0
  ]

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
    keys = if type in @admin_types, do: ["room", "signature" | keys], else: keys

    keys =
      if type == "manifest" and message["workload"] == "tactical_self_play",
        do: ["model_revision", "simulations" | keys],
        else: keys

    keys =
      if type == "manifest" and message["workload"] in ["combat", "run"] and
           Map.has_key?(message, "ascension"),
         do: ["ascension" | keys],
         else: keys

    if map_size(message) == length(keys) and Enum.all?(keys, &Map.has_key?(message, &1)) and
         valid_fields?(type, message),
       do: :ok,
       else: {:error, :invalid_message}
  end

  def validate(_message), do: {:error, :invalid_message}

  def version, do: @version

  @doc "Signs an admin command with a raw Ed25519 private key."
  def sign(%{"type" => type} = message, room, private_key) when type in @admin_types do
    message = Map.put(message, "room", room)
    placeholder = Map.put(message, "signature", String.duplicate("0", 128))

    with :ok <- validate(placeholder) do
      signature = :crypto.sign(:eddsa, :none, canonical(placeholder), [private_key, :ed25519])
      {:ok, %{placeholder | "signature" => Base.encode16(signature, case: :lower)}}
    end
  end

  @doc "Verifies a command against the room and raw Ed25519 public key pinned by the peer."
  def verify_admin(%{"type" => type} = message, {room, public_key}) when type in @admin_types do
    with :ok <- validate(message),
         true <- message["room"] == room,
         true <- is_binary(public_key) and byte_size(public_key) == 32,
         {:ok, signature} <- Base.decode16(message["signature"], case: :lower),
         true <-
           :crypto.verify(:eddsa, :none, canonical(message), signature, [public_key, :ed25519]) do
      :ok
    else
      _ -> {:error, :invalid_admin_signature}
    end
  end

  def verify_admin(_message, _authority), do: {:error, :invalid_admin_signature}

  # Sorted JSON object keys. Admin fields are exclusively restricted ASCII and safe integers.
  defp canonical(message) do
    fields =
      message
      |> Map.delete("signature")
      |> Enum.sort()
      |> Enum.map_join(",", fn {key, value} -> JSON.encode!(key) <> ":" <> JSON.encode!(value) end)

    "{" <> fields <> "}"
  end

  def new(%{"type" => "manifest"} = manifest, authority) do
    with :ok <- verify_admin(manifest, authority),
         do: {:ok, %__MODULE__{manifest: manifest, authority: authority}}
  end

  def claim(state, %{"type" => "claim"} = message, now_ms) do
    with :ok <- validate_chunk(state, message) do
      index = message["chunk_index"]

      cond do
        state.status != "active" ->
          {:error, :inactive}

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
    with :ok <- verify_admin(message, state.authority) do
      cond do
        message["manifest_id"] != state.manifest["id"] ->
          {:error, :wrong_manifest}

        message["revision"] <= state.revision ->
          {:error, :stale_revision}

        true ->
          {:ok,
           %{state | status: message["status"], revision: message["revision"], lifecycle: message}}
      end
    end
  end

  @doc "Joins replicas keyed by manifest ID under a pinned authority, excluding incoming leases."
  def merge(left, right, authority) do
    Enum.reduce_while(right, {:ok, left}, fn {id, incoming}, {:ok, replica} ->
      result =
        with {:ok, initial} <- new(incoming.manifest, authority),
             do: merge_manifest(Map.get(replica, id, initial), incoming, authority)

      case result do
        {:ok, merged} -> {:cont, {:ok, Map.put(replica, id, merged)}}
        error -> {:halt, error}
      end
    end)
  end

  defp merge_manifest(
         %{manifest: manifest, authority: authority} = left,
         %{manifest: manifest} = right,
         authority
       ) do
    with {:ok, left} <- merge_lifecycle(left, right.lifecycle) do
      Enum.reduce_while(right.results, {:ok, left}, fn {_index, message}, {:ok, state} ->
        case accept_result(state, message) do
          {:ok, _, updated} -> {:cont, {:ok, updated}}
          error -> {:halt, error}
        end
      end)
    end
  end

  defp merge_manifest(_left, _right, _authority), do: {:error, :manifest_conflict}

  defp merge_lifecycle(state, nil), do: {:ok, state}

  defp merge_lifecycle(state, message) do
    case update_lifecycle(state, message) do
      {:error, :stale_revision} -> {:ok, state}
      result -> result
    end
  end

  def inventory(replica) do
    manifests =
      Map.new(replica, fn {id, state} ->
        bytes = div(state.manifest["chunk_count"] + 7, 8)
        bits = Enum.reduce(Map.keys(state.results), 0, &Bitwise.bor(&2, Bitwise.bsl(1, &1)))

        {id,
         Map.merge(%{"status" => state.status, "revision" => state.revision}, %{
           "trained" => false,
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
           if state.lifecycle && (is_nil(known) or state.revision > known["revision"]),
             do: [state.lifecycle],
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

  defp valid_fields?("hello", %{"runtime" => "control_plane"} = message) do
    identifier?(message["peer_id"]) and message["workers"] === 0 and
      identifier?(message["engine_version"])
  end

  defp valid_fields?("hello", message) do
    identifier?(message["peer_id"]) and identifier?(message["runtime"]) and
      positive?(message["workers"]) and message["workers"] <= 64 and
      identifier?(message["engine_version"])
  end

  defp valid_fields?("manifest", message) do
    admin_fields?(message) and identifier?(message["id"]) and message["id"] not in [".", ".."] and
      valid_workload?(message) and
      nonnegative?(message["start_seed"]) and positive?(message["chunk_size"]) and
      positive?(message["chunk_count"]) and message["chunk_count"] <= @max_chunks and
      identifier?(message["engine_version"]) and
      message["start_seed"] + message["chunk_size"] * message["chunk_count"] - 1 <= @max_integer
  end

  defp valid_fields?("lifecycle", message) do
    admin_fields?(message) and identifier?(message["manifest_id"]) and
      lifecycle_fields?(message) and positive?(message["revision"])
  end

  defp valid_fields?("presence", message) do
    rates = message["slot_sims_per_sec_milli"]

    identifier?(message["peer_id"]) and is_list(rates) and length(rates) <= 64 and
      Enum.all?(rates, &nonnegative?/1)
  end

  defp valid_fields?("sync_done", _message), do: true

  defp valid_fields?("sync", %{"manifests" => manifests}) do
    is_map(manifests) and
      Enum.all?(manifests, fn {id, entry} ->
        identifier?(id) and is_map(entry) and map_size(entry) == 4 and lifecycle_fields?(entry) and
          is_boolean(entry["trained"]) and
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

  defp valid_workload?(%{"workload" => "tactical_self_play"} = message) do
    digest?(message["model_revision"]) and message["simulations"] in 1..64//1 and
      message["chunk_size"] in 1..4//1
  end

  defp valid_workload?(message),
    do: message["workload"] in ["combat", "run"] and Map.get(message, "ascension", 0) in 0..13

  defp admin_fields?(%{"room" => room, "signature" => signature}) do
    is_binary(room) and room =~ ~r/\A[A-Za-z0-9_-]{1,64}\z/ and
      is_binary(signature) and signature =~ ~r/\A[0-9a-f]{128}\z/
  end

  defp lifecycle_fields?(message),
    do: message["status"] in @statuses and nonnegative?(message["revision"])

  defp identifier?(value), do: is_binary(value) and value =~ ~r/\A[A-Za-z0-9_.:-]{1,128}\z/
  defp digest?(value), do: is_binary(value) and value =~ ~r/\A[0-9a-f]{64}\z/
  defp nonnegative?(value), do: is_integer(value) and value in 0..@max_integer
  defp positive?(value), do: nonnegative?(value) and value > 0

  defp summary?(summary) when is_map(summary) do
    fields =
      if is_map_key(summary, "total_floors"), do: @campaign_summary_fields, else: @summary_fields

    map_size(summary) == length(fields) and
      Enum.all?(fields, &nonnegative?(Map.get(summary, &1)))
  end

  defp summary?(_summary), do: false
end
