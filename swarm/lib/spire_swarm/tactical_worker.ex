defmodule SpireSwarm.TacticalWorker do
  @moduledoc false

  alias Spire.Codec
  alias SpireML.Tactical.Position
  alias SpireSwarm.{CampaignSelfPlay, Tactical, Tensor, Trace}
  alias SpireTactical.Timing

  def configure(json) do
    metadata = JSON.decode!(json)
    %{schema: Tensor.schema!(metadata), metadata: metadata}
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

  def experience(seed, simulations, %{schema: schema, metadata: metadata}) do
    Tactical.experience(seed, guide(schema), Tactical.options(metadata, simulations, 120))
  end

  def trace(seed, simulations, episode, %{schema: schema, metadata: metadata}) do
    Trace.tactical(
      seed,
      guide(schema),
      Tactical.options(metadata, simulations, 120),
      JSON.decode!(episode)
    )
  end

  def campaign(seed, simulations, %{
        strategic_schema: strategic_schema,
        schema: schema,
        metadata: metadata
      }) do
    options = Tactical.options(metadata, simulations, 150)

    {_, episode} =
      CampaignSelfPlay.play(seed, strategic_guide(strategic_schema), guide(schema), options)

    episode
  end

  def campaign_trace(seed, simulations, digest, %{
        strategic_schema: strategic_schema,
        schema: schema,
        metadata: metadata
      }) do
    Trace.campaign(
      seed,
      strategic_guide(strategic_schema),
      guide(schema),
      Tactical.options(metadata, simulations, 150),
      digest
    )
  end

  defp strategic_guide(schema) do
    fn frame ->
      [prediction] =
        [CampaignSelfPlay.prepare(frame)]
        |> Tensor.pack(schema)
        |> predict_packed("({packed}) => globalThis.spireStrategicPredict(packed)")

      prediction
    end
  end

  def frames(json, %{schema: schema}) do
    frames =
      json |> JSON.decode!() |> Enum.map(&(&1 |> Codec.decode_combat() |> Position.frame()))

    predict(frames, schema)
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
