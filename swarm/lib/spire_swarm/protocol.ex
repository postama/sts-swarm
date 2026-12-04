defmodule SpireSwarm.Protocol do
  @moduledoc """
  Version 1 JSON messages with string keys and JavaScript-safe integers.
  Leases use receiver-local monotonic time in milliseconds. Results can
  arrive after a lease expires; the first result for each chunk is retained.
  """

  @version 1
  @max_integer 9_007_199_254_740_991
  @summary_fields ~w(count wins losses truncated hp decisions act_ii act_iii)
  @fields %{
    "hello" => ~w(peer_id runtime workers engine_version),
    "manifest" => ~w(id workload start_seed chunk_size chunk_count engine_version),
    "claim" => ~w(manifest_id chunk_index peer_id lease_ms),
    "result" => ~w(manifest_id chunk_index peer_id digest summary)
  }

  defstruct [:manifest, leases: %{}, results: %{}]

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
        Map.has_key?(state.results, index) -> {:error, :completed}
        Map.get(state.leases, index, now_ms) > now_ms -> {:error, :leased}
        true -> {:ok, put_in(state.leases[index], now_ms + message["lease_ms"])}
      end
    end
  end

  def accept_result(state, %{"type" => "result"} = message) do
    with :ok <- validate_chunk(state, message) do
      index = message["chunk_index"]
      digest = message["digest"]

      case Map.fetch(state.results, index) do
        {:ok, %{"digest" => ^digest}} ->
          {:ok, :duplicate, state}

        {:ok, _result} ->
          {:error, :digest_conflict}

        :error ->
          if message["summary"]["count"] == state.manifest["chunk_size"] do
            state = put_in(state.results[index], message)
            {:ok, :accepted, %{state | leases: Map.delete(state.leases, index)}}
          else
            {:error, :invalid_summary}
          end
      end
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
      positive?(message["chunk_count"]) and identifier?(message["engine_version"]) and
      message["start_seed"] + message["chunk_size"] * message["chunk_count"] - 1 <= @max_integer
  end

  defp valid_fields?(type, message) do
    identifier?(message["manifest_id"]) and nonnegative?(message["chunk_index"]) and
      identifier?(message["peer_id"]) and
      case type do
        "claim" -> positive?(message["lease_ms"])
        "result" -> digest?(message["digest"]) and summary?(message["summary"])
      end
  end

  defp identifier?(value), do: is_binary(value) and value =~ ~r/\A[A-Za-z0-9_.:-]{1,128}\z/
  defp digest?(value), do: is_binary(value) and value =~ ~r/\A[0-9a-f]{64}\z/
  defp nonnegative?(value), do: is_integer(value) and value in 0..@max_integer
  defp positive?(value), do: nonnegative?(value) and value > 0

  defp summary?(summary) do
    is_map(summary) and map_size(summary) == length(@summary_fields) and
      Enum.all?(@summary_fields, &nonnegative?(Map.get(summary, &1)))
  end
end
