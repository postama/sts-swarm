defmodule SpireSwarm.TacticalWorker do
  @moduledoc false

  alias Spire.Codec
  alias SpireML.Tactical.Position
  alias SpireSwarm.{CampaignSelfPlay, Tactical, Tensor, Trace}
  alias SpireTactical.Timing

  def configure(json) do
    metadata = JSON.decode!(json)
    strategic = if metadata["strategic"], do: Tensor.schema!(metadata["strategic"])
    %{schema: Tensor.schema!(metadata), strategic: strategic, metadata: metadata}
  end

  def run(json, simulations, limit, %{schema: schema, metadata: metadata}) do
    {combat, deck, rng} = json |> JSON.decode!() |> Tactical.decode_case()
    options = Tactical.options(metadata, simulations, limit)

    guide = fn frame ->
      [prediction] = predict([frame], schema)
      prediction
    end

    {result, times} = Timing.capture(fn -> Tactical.run(combat, deck, rng, guide, options) end)
    Map.put(result, :timings, times)
  end

  def run_batch(json, simulations, limit, %{schema: schema, metadata: metadata}) do
    cases = json |> JSON.decode!() |> Enum.map(&Tactical.decode_case/1)
    options = Tactical.options(metadata, simulations, limit)

    {results, times} =
      Timing.capture(fn -> Tactical.run_batch(cases, &predict(&1, schema), options) end)

    %{results: results, timings: times}
  end

  def experience(seed, simulations, options, %{schema: schema, metadata: metadata}) do
    :erlang.process_flag(:fullsweep_after, 0)

    Tactical.experience(
      seed,
      guide(schema),
      Keyword.merge(Tactical.options(metadata, simulations, Tactical.experience_limit()), options)
    )
  end

  def trace(seed, simulations, episode, options, %{schema: schema, metadata: metadata}) do
    Trace.tactical(
      seed,
      guide(schema),
      Keyword.merge(
        Tactical.options(metadata, simulations, Tactical.experience_limit()),
        options
      ),
      JSON.decode!(episode)
    )
  end

  def campaign(seed, simulations, checkpoint, digest, options, state) do
    %{schema: schema, strategic: strategic, metadata: metadata} = state
    :erlang.process_flag(:fullsweep_after, 0)
    options = Keyword.merge(Tactical.options(metadata, simulations, 150), [slice: 32] ++ options)
    observer = if digest != "", do: Trace

    # Checkpoints only cross the local worker bridge. The browser never loads a
    # checkpoint from a peer and discards it when the episode finishes.
    checkpoint =
      if checkpoint != "",
        do: checkpoint |> Base.decode64!() |> :erlang.binary_to_term()

    case CampaignSelfPlay.segment(
           seed,
           checkpoint,
           strategic_guide(strategic),
           guide(schema),
           options,
           observer
         ) do
      {:continue, state} ->
        %{checkpoint: state |> :erlang.term_to_binary([:compressed]) |> Base.encode64()}

      {result, episode} when observer == Trace ->
        %{trace: Trace.verify_campaign(seed, result, episode, digest)}

      {_, [_, summary | _] = episode} ->
        %{
          episode:
            episode |> CampaignSelfPlay.encode_episode() |> :zlib.gzip() |> Base.encode64(),
          summary: summary
        }
    end
  end

  defp strategic_guide(schema) do
    fn prepared ->
      packed = Timing.measure(:encoding_ms, fn -> Tensor.pack([prepared], schema) end)

      [prediction] =
        predict_packed(packed, "({packed}) => globalThis.spireStrategicPredict(packed)")

      prediction
    end
  end

  def frames(json, %{schema: schema}) do
    frames =
      json |> JSON.decode!() |> Enum.map(&(&1 |> Codec.decode_combat() |> Position.frame()))

    predict(frames, schema)
  end

  def bridge_probe(json, %{schema: schema}) do
    frames =
      json |> JSON.decode!() |> Enum.map(&(&1 |> Codec.decode_combat() |> Position.frame()))

    binary = frames |> Enum.map(&Tactical.prepare/1) |> Tensor.pack(schema)
    digest = SpireSwarm.Experience.digest(binary)

    callback = """
    async ({packed, base64}) => {
      const bytes = base64 ? Uint8Array.fromBase64(packed) :
        typeof packed === "string" ? new TextEncoder().encode(packed) : new Uint8Array(packed);
      const hash = await crypto.subtle.digest("SHA-256", bytes);
      return new Uint8Array(hash).toHex();
    }
    """

    for base64 <- [true, false], into: %{} do
      started = System.monotonic_time(:microsecond)

      replies =
        for _ <- 1..20 do
          data = if base64, do: Base.encode64(binary), else: binary
          Popcorn.JS.run(callback, %{packed: data, base64: base64}, timeout: 2_000)
        end

      elapsed = System.monotonic_time(:microsecond) - started

      {if(base64, do: "base64", else: "raw"),
       %{
         bytes: byte_size(binary),
         samples: length(replies),
         mean_ms: elapsed / 20_000,
         exact: Enum.count(replies, &(&1 == {:ok, digest}))
       }}
    end
  end

  defp guide(schema) do
    fn frame ->
      [prediction] = predict([frame], schema)
      prediction
    end
  end

  defp predict(frames, schema) do
    Tactical.predict_frames(frames, schema, fn packed ->
      predict_packed(packed, "({packed}) => globalThis.spireTacticalPredict(packed)")
    end)
  end

  defp predict_packed(packed, callback) do
    packed = Timing.measure(:encoding_ms, fn -> Base.encode64(packed) end)

    response =
      Timing.measure(:callback_ms, fn ->
        Popcorn.JS.run!(callback, %{packed: packed}, timeout: 60_000)
        |> JSON.decode!()
      end)

    Timing.add(:inference_ms, response["inferenceMs"])
    Timing.add(:encoding_ms, response["encodingMs"])
    Timing.add(:js_encoding_ms, response["encodingMs"])
    Timing.add(:inference_calls, 1)

    Enum.map(response["predictions"], fn %{"policy" => policy, "value" => value} ->
      %{policy: policy, value: value}
    end)
  end
end
