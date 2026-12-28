defmodule SpireSwarm.Protocol do
  @moduledoc """
  Protocol v3 wire validation, canonical JSON serialization, and Ed25519
  authority signing/verification for the Spire Swarm mesh.
  """

  import Bitwise

  @protocol_version 3
  @max_series_rounds 200
  @max_lease_ms 15_000
  @gradient_batch_ms 35_000
  @max_chunks 1024
  @blob_part_bytes 12 * 1024
  @max_blob_parts 2048
  @max_safe_integer 9_007_199_254_740_991

  @admin_types ~w(manifest lifecycle training gradient_batch)
  @statuses ~w(active paused canceled)
  @campaign_characters ~w(ironclad silent defect watcher)

  @fields %{
    "hello" => ~w(peer_id runtime workers engine_version),
    "manifest" => ~w(id workload start_seed chunk_size chunk_count engine_version),
    "claim" => ~w(manifest_id chunk_index peer_id ttl_ms),
    "result" => ~w(manifest_id chunk_index peer_id digest summary),
    "gradient_batch" => ~w(id parent_id parent_revision input_digest ttl_ms),
    "gradient_result" => ~w(manifest_id chunk_index peer_id digest),
    "lifecycle" => ~w(manifest_id status revision),
    "training" =>
      ~w(manifest_id model_revision initial_loss epochs examples optimizer_steps completed_at),
    "blob_request" => ~w(digest),
    "blob_part" => ~w(digest index parts data),
    "presence" => ~w(peer_id slot_sims_per_sec_milli),
    "sync" => ~w(manifests),
    "sync_done" => []
  }

  @campaign_fields ~w(model_revision simulations character strategic_replay_rounds tactical_replay_rounds)
  @strategic_report_fields ~w(strategic_initial_loss strategic_epochs strategic_examples strategic_optimizer_steps analytics_revision)
  @learning_fields ~w(series_id round rounds ascension width layers heads learning_rate phase eval_runs created_at)
  @launch_provenance_fields ~w(launch_mode optimizer_state init_seed parent_model_revision)
  @optional_learning_fields ~w(eval_start_seed eval_panel eval_role label) ++
                              @launch_provenance_fields
  @final_eval_roles ~w(baseline candidate)
  @summary_fields ~w(count wins losses truncated hp decisions act_ii act_iii total_floors combats combat_wins combat_hp combat_deck_size card_claims card_skips)
  @sync_entry_fields ~w(status revision completed trained)

  @manifest_compare_keys Map.fetch!(@fields, "manifest") ++
                           @learning_fields ++
                           @optional_learning_fields ++
                           @campaign_fields ++
                           ~w(room type protocol_version)

  @identifier_re ~r/\A[A-Za-z0-9_.:-]{1,128}\z/
  @room_re ~r/\A[A-Za-z0-9_-]{1,64}\z/
  @hex_re ~r/\A[0-9a-f]+\z/
  @completed_hex_re ~r/\A(?:[0-9a-f]{2})+\z/

  @type authority :: %{
          room: String.t(),
          public_key: binary(),
          public_hex: String.t()
        }

  def protocol_version, do: @protocol_version
  def max_series_rounds, do: @max_series_rounds
  def max_lease_ms, do: @max_lease_ms
  def gradient_batch_ms, do: @gradient_batch_ms
  def max_chunks, do: @max_chunks
  def blob_part_bytes, do: @blob_part_bytes
  def max_blob_parts, do: @max_blob_parts
  def campaign_characters, do: @campaign_characters

  def constants do
    %{
      "protocol_version" => @protocol_version,
      "max_series_rounds" => @max_series_rounds,
      "max_lease_ms" => @max_lease_ms,
      "gradient_batch_ms" => @gradient_batch_ms,
      "max_chunks" => @max_chunks,
      "blob_part_bytes" => @blob_part_bytes,
      "max_blob_parts" => @max_blob_parts,
      "campaign_characters" => @campaign_characters
    }
  end

  @spec round_id(String.t(), pos_integer()) :: String.t()
  def round_id(series, round), do: "#{series}:#{round}"

  @spec eval_id(String.t(), pos_integer()) :: String.t()
  def eval_id(series, round), do: "#{round_id(series, round)}:eval"

  @spec final_eval_id(String.t(), String.t()) :: String.t()
  def final_eval_id(series, role), do: "#{series}:final:#{role}"

  @spec valid_room?(term()) :: boolean()
  def valid_room?(value) when is_binary(value), do: Regex.match?(@room_re, value)
  def valid_room?(_), do: false

  @spec same_manifest?(map(), map()) :: boolean()
  def same_manifest?(left, right) when is_map(left) and is_map(right) do
    Enum.all?(@manifest_compare_keys, fn key ->
      Map.get(left, key) === Map.get(right, key)
    end)
  end

  @spec same_summary?(map(), map()) :: boolean()
  def same_summary?(left, right) when is_map(left) and is_map(right) do
    Enum.all?(@summary_fields, fn key ->
      Map.get(left, key) === Map.get(right, key)
    end)
  end

  @spec validate(term()) :: {:ok, map()} | {:error, :version_mismatch | :invalid_message}
  def validate(message) when is_map(message) do
    cond do
      Map.has_key?(message, "protocol_version") and
          Map.get(message, "protocol_version") !== @protocol_version ->
        {:error, :version_mismatch}

      valid_message?(message) ->
        {:ok, message}

      true ->
        {:error, :invalid_message}
    end
  end

  def validate(_), do: {:error, :invalid_message}

  @spec wire_message(String.t(), map()) ::
          {:ok, map()} | {:error, :version_mismatch | :invalid_message}
  def wire_message(type, body) when is_binary(type) and is_map(body) do
    body
    |> Map.put("type", type)
    |> Map.put("protocol_version", @protocol_version)
    |> validate()
  end

  @spec encode(map()) :: {:ok, String.t()} | {:error, :version_mismatch | :invalid_message}
  def encode(message) do
    with {:ok, valid} <- validate(message) do
      {:ok, encode_json(valid)}
    end
  end

  @spec decode(String.t()) ::
          {:ok, map()} | {:error, :invalid_json | :version_mismatch | :invalid_message}
  def decode(json) when is_binary(json) do
    case JSON.decode(json) do
      {:ok, term} -> validate(term)
      {:error, _} -> {:error, :invalid_json}
    end
  end

  def decode(_), do: {:error, :invalid_json}

  @doc """
  Encodes a message into the canonical sorted-key JSON payload used for Ed25519
  admin signatures (matching JavaScript `JSON.stringify` over top-level sorted keys
  excluding `"signature"`).
  """
  @spec canonical_payload(map()) :: binary()
  def canonical_payload(message) when is_map(message) do
    message
    |> Map.delete("signature")
    |> encode_sorted_object()
  end

  @spec pin_authority(String.t(), String.t()) ::
          {:ok, authority()} | {:error, :invalid_room | :invalid_public_key}
  def pin_authority(room, public_hex) do
    cond do
      not valid_room?(room) ->
        {:error, :invalid_room}

      not hex?(public_hex, 32) ->
        {:error, :invalid_public_key}

      true ->
        {:ok, public_key} = Base.decode16(public_hex, case: :lower)
        {:ok, %{room: room, public_key: public_key, public_hex: public_hex}}
    end
  end

  @spec prepare_admin(String.t(), map(), String.t(), pos_integer() | nil) ::
          {:ok, %{message: map(), payload: binary()}}
          | {:error, :invalid_admin_message | :version_mismatch | :invalid_message}
  def prepare_admin(type, body, room, now_ms \\ nil)

  def prepare_admin(type, body, room, now_ms)
      when type in @admin_types and is_map(body) and is_binary(room) do
    timestamp = now_ms || System.system_time(:millisecond)

    body =
      case type do
        "training" -> Map.put_new(body, "completed_at", timestamp)
        "manifest" -> Map.put_new(body, "created_at", timestamp)
        _ -> body
      end

    draft = Map.put(body, "room", room) |> Map.put("signature", String.duplicate("0", 128))

    with {:ok, message} <- wire_message(type, draft) do
      {:ok, %{message: message, payload: canonical_payload(message)}}
    end
  end

  def prepare_admin(_type, _body, _room, _now_ms), do: {:error, :invalid_admin_message}

  @spec sign_admin(String.t(), map(), String.t(), binary(), pos_integer() | nil) ::
          {:ok, map()} | {:error, :invalid_admin_message | :version_mismatch | :invalid_message}
  def sign_admin(type, body, room, private_key, now_ms \\ nil)

  def sign_admin(type, body, room, private_key, now_ms) when is_binary(private_key) do
    with {:ok, %{message: message, payload: payload}} <- prepare_admin(type, body, room, now_ms) do
      sig =
        :crypto.sign(:eddsa, :none, payload, [private_key, :ed25519])
        |> Base.encode16(case: :lower)

      {:ok, Map.put(message, "signature", sig)}
    end
  end

  def sign_admin(_type, _body, _room, _private_key, _now_ms), do: {:error, :invalid_admin_message}

  def verify_admin(message, %{room: room, public_key: public_key}) do
    with {:ok, valid} <- validate(message) do
      if valid["type"] in @admin_types and valid["room"] === room do
        {:ok, sig} = Base.decode16(valid["signature"], case: :lower)

        if :crypto.verify(
             :eddsa,
             :none,
             canonical_payload(valid),
             sig,
             [public_key, :ed25519]
           ) do
          :ok
        else
          {:error, :invalid_admin_signature}
        end
      else
        {:error, :invalid_admin_signature}
      end
    end
  end

  @spec encode_completed_bitset(pos_integer(), Enumerable.t()) :: String.t()
  def encode_completed_bitset(chunk_count, completed_indices) do
    byte_count = div(chunk_count + 7, 8)
    index_set = MapSet.new(completed_indices)

    for byte_idx <- 0..(byte_count - 1), into: <<>> do
      byte =
        Enum.reduce(0..7, 0, fn bit, acc ->
          if MapSet.member?(index_set, (byte_idx <<< 3) + bit),
            do: acc ||| 1 <<< bit,
            else: acc
        end)

      <<byte::8>>
    end
    |> Base.encode16(case: :lower)
  end

  @spec chunk_completed?(String.t() | nil, non_neg_integer()) :: boolean()
  def chunk_completed?(nil, _index), do: false

  def chunk_completed?(completed_hex, index)
      when is_binary(completed_hex) and is_integer(index) and index >= 0 do
    offset = 2 * (index >>> 3)

    if offset + 2 <= byte_size(completed_hex) do
      hex_byte = binary_part(completed_hex, offset, 2)

      case Integer.parse(hex_byte, 16) do
        {byte, ""} -> (byte &&& 1 <<< rem(index, 8)) != 0
        _ -> false
      end
    else
      false
    end
  end

  # --- Validation helpers ---

  defp valid_message?(%{"protocol_version" => @protocol_version, "type" => type} = m)
       when is_binary(type) do
    case Map.fetch(@fields, type) do
      {:ok, base_fields} ->
        admin = type in @admin_types
        auth_fields = if admin, do: ["room", "signature"], else: []

        extra =
          case type do
            "manifest" ->
              @learning_fields ++
                @campaign_fields ++
                Enum.filter(@optional_learning_fields, &Map.has_key?(m, &1))

            "training" ->
              @strategic_report_fields

            "lifecycle" ->
              if Map.has_key?(m, "reissue_chunks"), do: ["reissue_chunks"], else: []

            "result" ->
              if Map.has_key?(m, "reissue_revision"), do: ["reissue_revision"], else: []

            _ ->
              []
          end

        expected_keys = ["type", "protocol_version"] ++ base_fields ++ extra ++ auth_fields

        has_exact_fields?(m, expected_keys) and
          valid_fields?(type, m) and
          (not admin or (valid_room?(m["room"]) and hex?(m["signature"], 64)))

      :error ->
        false
    end
  end

  defp valid_message?(_), do: false

  defp has_exact_fields?(map, keys) when is_map(map) do
    map_size(map) == length(keys) and Enum.all?(keys, &Map.has_key?(map, &1))
  end

  defp has_exact_fields?(_, _), do: false

  defp valid_fields?("hello", m) do
    identifier?(m["peer_id"]) and
      identifier?(m["runtime"]) and
      nonnegative?(m["workers"]) and
      m["workers"] <= 64 and
      identifier?(m["engine_version"]) and
      if(m["runtime"] == "control_plane", do: m["workers"] == 0, else: positive?(m["workers"]))
  end

  defp valid_fields?("manifest", m) do
    identifier?(m["id"]) and
      m["id"] not in [".", ".."] and
      identifier?(m["engine_version"]) and
      valid_campaign?(m)
  end

  defp valid_fields?("claim", m) do
    valid_chunk_fields?(m) and integer_in?(m["ttl_ms"], 1, @max_lease_ms)
  end

  defp valid_fields?("result", m) do
    valid_chunk_fields?(m) and hex?(m["digest"], 32) and valid_summary?(m["summary"]) and
      positive?(Map.get(m, "reissue_revision", 1))
  end

  defp valid_fields?("gradient_batch", m) do
    hex?(m["id"], 32) and identifier?(m["parent_id"]) and
      nonnegative?(m["parent_revision"]) and hex?(m["input_digest"], 32) and
      integer_in?(m["ttl_ms"], 1, @gradient_batch_ms)
  end

  defp valid_fields?("gradient_result", m) do
    valid_chunk_fields?(m) and m["chunk_index"] == 0 and hex?(m["digest"], 32)
  end

  defp valid_fields?("lifecycle", m) do
    identifier?(m["manifest_id"]) and
      valid_lifecycle?(m) and
      positive?(m["revision"]) and
      valid_reissue_chunks?(m)
  end

  defp valid_fields?("training", m) do
    identifier?(m["manifest_id"]) and
      hex?(m["model_revision"], 32) and
      positive?(m["completed_at"]) and
      loss?(m["initial_loss"]) and
      positive?(m["examples"]) and
      positive?(m["optimizer_steps"]) and
      epochs?(m["epochs"], &loss?/1) and
      hex?(m["analytics_revision"], 32) and
      finite_number?(m["strategic_initial_loss"]) and
      nonnegative?(m["strategic_examples"]) and
      nonnegative?(m["strategic_optimizer_steps"]) and
      if(m["strategic_examples"] == 0,
        do: m["strategic_epochs"] == [],
        else: epochs?(m["strategic_epochs"], &finite_number?/1)
      )
  end

  defp valid_fields?("blob_request", m), do: hex?(m["digest"], 32)

  defp valid_fields?("blob_part", m) do
    hex?(m["digest"], 32) and
      positive?(m["parts"]) and
      m["parts"] <= @max_blob_parts and
      nonnegative?(m["index"]) and
      m["index"] < m["parts"] and
      is_binary(m["data"]) and
      byte_size(m["data"]) > 0 and
      byte_size(m["data"]) <= div(@blob_part_bytes * 4, 3)
  end

  defp valid_fields?("presence", m) do
    identifier?(m["peer_id"]) and
      is_list(m["slot_sims_per_sec_milli"]) and
      length(m["slot_sims_per_sec_milli"]) <= 64 and
      Enum.all?(m["slot_sims_per_sec_milli"], &nonnegative?/1)
  end

  defp valid_fields?("sync_done", _m), do: true

  defp valid_fields?("sync", %{"manifests" => manifests}) when is_map(manifests) do
    Enum.all?(manifests, fn {id, entry} ->
      identifier?(id) and
        has_exact_fields?(entry, @sync_entry_fields) and
        valid_lifecycle?(entry) and
        is_boolean(entry["trained"]) and
        is_binary(entry["completed"]) and
        byte_size(entry["completed"]) <= div(@max_chunks, 4) and
        Regex.match?(@completed_hex_re, entry["completed"])
    end)
  end

  defp valid_fields?("sync", _), do: false

  defp valid_chunk_fields?(m) do
    identifier?(m["manifest_id"]) and nonnegative?(m["chunk_index"]) and identifier?(m["peer_id"])
  end

  defp valid_lifecycle?(m) do
    m["status"] in @statuses and nonnegative?(m["revision"])
  end

  defp valid_reissue_chunks?(%{"reissue_chunks" => chunks, "status" => "active"})
       when is_list(chunks) and chunks != [] and length(chunks) <= @max_chunks do
    Enum.all?(chunks, &(nonnegative?(&1) and &1 < @max_chunks)) and
      strictly_increasing?(chunks)
  end

  defp valid_reissue_chunks?(%{"reissue_chunks" => _}), do: false
  defp valid_reissue_chunks?(_), do: true

  defp strictly_increasing?([_]), do: true
  defp strictly_increasing?([a, b | rest]), do: a < b and strictly_increasing?([b | rest])

  defp valid_summary?(summary) when is_map(summary) do
    has_exact_fields?(summary, @summary_fields) and
      Enum.all?(@summary_fields, fn key -> nonnegative?(summary[key]) end) and
      summary["count"] == 1 and
      summary["wins"] + summary["losses"] + summary["truncated"] == summary["count"] and
      summary["act_iii"] <= summary["act_ii"] and
      summary["act_ii"] <= summary["count"] and
      summary["combat_wins"] <= summary["combats"]
  end

  defp valid_summary?(_), do: false

  defp valid_campaign?(m) do
    m["workload"] == "campaign_self_play" and
      m["chunk_size"] == 1 and
      (m["character"] == "all" or m["character"] in @campaign_characters) and
      m["strategic_replay_rounds"] == 1 and
      m["tactical_replay_rounds"] == 3 and
      hex?(m["model_revision"], 32) and
      integer_in?(m["simulations"], 1, 64) and
      integer_in?(m["chunk_count"], 1, @max_chunks) and
      nonnegative?(m["start_seed"]) and
      identifier?(m["series_id"]) and
      integer_in?(m["rounds"], 1, @max_series_rounds) and
      integer_in?(m["round"], 1, m["rounds"]) and
      integer_in?(m["ascension"], 0, 13) and
      integer_in?(m["width"], 8, 128) and
      rem(m["width"], 2) == 0 and
      integer_in?(m["layers"], 1, 4) and
      integer_in?(m["heads"], 1, 8) and
      rem(m["width"], m["heads"]) == 0 and
      finite_number?(m["learning_rate"]) and
      m["learning_rate"] >= 1.0e-5 and
      m["learning_rate"] <= 0.1 and
      positive?(m["created_at"]) and
      integer_in?(m["eval_runs"], 0, 256) and
      valid_optional_label?(m) and
      valid_launch_provenance?(m) and
      valid_seed_plan?(m)
  end

  defp valid_launch_provenance?(m) do
    if Enum.any?(@launch_provenance_fields, &Map.has_key?(m, &1)) do
      case m["launch_mode"] do
        "fresh" ->
          m["optimizer_state"] == "fresh" and
            Map.has_key?(m, "init_seed") and
            nonnegative?(m["init_seed"]) and
            not Map.has_key?(m, "parent_model_revision")

        "resume" ->
          m["optimizer_state"] == "restored" and
            Map.has_key?(m, "parent_model_revision") and
            hex?(m["parent_model_revision"], 32) and
            not Map.has_key?(m, "init_seed") and
            (m["phase"] != "train" or m["round"] != 1 or
               m["model_revision"] == m["parent_model_revision"])

        _ ->
          false
      end
    else
      true
    end
  end

  defp valid_optional_label?(m) do
    case Map.fetch(m, "label") do
      :error ->
        true

      {:ok, label} ->
        is_binary(label) and label == String.trim(label) and String.length(label) <= 48
    end
  end

  defp valid_seed_plan?(m) do
    has_eval_seed = Map.has_key?(m, "eval_start_seed")
    eval_runs = m["eval_runs"]
    has_final_panel = Map.has_key?(m, "eval_panel") or Map.has_key?(m, "eval_role")
    is_final_eval = m["eval_panel"] == "final"

    cond do
      (eval_runs > 0 or has_eval_seed) and not nonnegative?(m["eval_start_seed"]) ->
        false

      has_final_panel and
          (not is_final_eval or m["phase"] != "eval" or m["eval_role"] not in @final_eval_roles) ->
        false

      true ->
        seed_limit = @max_safe_integer + 1
        eval_start = m["eval_start_seed"] || 0
        eval_end = eval_start + eval_runs

        cond do
          eval_end > seed_limit ->
            false

          m["phase"] == "eval" ->
            expected_id =
              if is_final_eval,
                do: final_eval_id(m["series_id"], m["eval_role"]),
                else: eval_id(m["series_id"], m["round"])

            m["id"] == expected_id and
              eval_runs > 0 and
              m["start_seed"] == eval_start and
              m["chunk_count"] == eval_runs

          m["phase"] == "train" ->
            final_id =
              if eval_runs > 0,
                do: eval_id(m["series_id"], m["rounds"]),
                else: round_id(m["series_id"], m["rounds"])

            if m["id"] == round_id(m["series_id"], m["round"]) and identifier?(final_id) do
              round_size = m["chunk_count"]
              train_start = m["start_seed"] - round_size * (m["round"] - 1)
              train_end = train_start + round_size * m["rounds"]

              train_start >= 0 and train_end <= seed_limit and
                (eval_runs == 0 or eval_end <= train_start or eval_start >= train_end)
            else
              false
            end

          true ->
            false
        end
    end
  end

  defp identifier?(value) when is_binary(value), do: Regex.match?(@identifier_re, value)
  defp identifier?(_), do: false

  defp nonnegative?(value) when is_integer(value) and value >= 0 and value <= @max_safe_integer,
    do: true

  defp nonnegative?(_), do: false

  defp positive?(value) when is_integer(value) and value > 0 and value <= @max_safe_integer,
    do: true

  defp positive?(_), do: false

  defp integer_in?(value, min, max) when is_integer(value) and value >= min and value <= max,
    do: true

  defp integer_in?(_, _, _), do: false

  defp finite_number?(value) when is_integer(value) or is_float(value), do: true
  defp finite_number?(_), do: false

  defp loss?(value) when (is_integer(value) or is_float(value)) and value >= 0, do: true
  defp loss?(_), do: false

  defp epochs?(rows, valid_loss) when is_list(rows) and length(rows) == 3 do
    Enum.all?(rows, fn
      [first, second] -> valid_loss.(first) and loss?(second)
      _ -> false
    end)
  end

  defp epochs?(_, _), do: false

  defp hex?(value, byte_length)
       when is_binary(value) and byte_size(value) == byte_length * 2 do
    Regex.match?(@hex_re, value)
  end

  defp hex?(_, _), do: false

  # --- JS-compatible JSON encoding (for exact canonical signature parity) ---

  defp encode_sorted_object(map) do
    entries =
      map
      |> Map.keys()
      |> Enum.sort()
      |> Enum.map(fn key ->
        [JSON.encode_to_iodata!(key), ?:, encode_json_iodata(Map.fetch!(map, key))]
      end)
      |> Enum.intersperse(?,)

    IO.iodata_to_binary([?{, entries, ?}])
  end

  defp encode_json(value), do: IO.iodata_to_binary(encode_json_iodata(value))

  defp encode_json_iodata(value) when is_map(value), do: encode_sorted_object(value)

  defp encode_json_iodata(value) when is_list(value) do
    [?[, value |> Enum.map(&encode_json_iodata/1) |> Enum.intersperse(?,), ?]]
  end

  defp encode_json_iodata(value) when is_float(value) do
    # Match ECMAScript Number.prototype.toString / JSON.stringify:
    # whole floats (e.g. 1.0) serialize without ".0", and numbers in
    # [1.0e-6, 1.0e21) serialize in fixed decimal notation rather than scientific.
    cond do
      value == 0.0 ->
        "0"

      trunc(value) == value and abs(value) < 1.0e21 ->
        Integer.to_string(trunc(value))

      true ->
        js_float_to_string(value)
    end
  end

  defp encode_json_iodata(value), do: JSON.encode_to_iodata!(value)

  defp js_float_to_string(value) do
    raw = Float.to_string(value)

    case String.split(raw, "e") do
      [mantissa, exp_str] ->
        exp = String.to_integer(exp_str)

        if exp >= -6 and exp < 21 do
          expand_scientific(mantissa, exp)
        else
          # JS uses e+N / e-N without leading zeros on exponent and drops ".0"
          clean_mantissa = String.replace(mantissa, ~r/\.0+\z/, "")
          sign = if exp >= 0, do: "+", else: "-"
          "#{clean_mantissa}e#{sign}#{abs(exp)}"
        end

      [plain] ->
        plain
    end
  end

  defp expand_scientific(mantissa, exp) do
    {sign, unsigned} =
      if String.starts_with?(mantissa, "-"),
        do: {"-", String.slice(mantissa, 1..-1//1)},
        else: {"", mantissa}

    [int_part, frac_part] =
      case String.split(unsigned, ".") do
        [i, f] -> [i, String.trim_trailing(f, "0")]
        [i] -> [i, ""]
      end

    digits = int_part <> frac_part
    decimal_pos = byte_size(int_part) + exp

    formatted =
      cond do
        decimal_pos <= 0 ->
          "0." <> String.duplicate("0", -decimal_pos) <> digits

        decimal_pos >= byte_size(digits) ->
          digits <> String.duplicate("0", decimal_pos - byte_size(digits))

        true ->
          String.slice(digits, 0, decimal_pos) <> "." <> String.slice(digits, decimal_pos..-1//1)
      end

    sign <> formatted
  end
end
