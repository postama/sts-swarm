defmodule SpireML.Native do
  @moduledoc "Rustler NIF bridge to `spire_core` for simulation, feature packing, MCTS, and self-play."

  use Rustler,
    otp_app: :spire_ml,
    crate: "spire_nif",
    path: "../rust/crates/spire_nif",
    mode: :release

  alias SpireML.Export.Graph

  @version 3
  @scales %{
    hp: 20,
    max_hp: 20,
    damage: 8,
    block: 20,
    energy: 6,
    strength: 8,
    weak: 4,
    vulnerable: 4,
    miracles: 5,
    count: 8,
    turns: 8,
    gold: 70,
    die_step: 6,
    poison_delta: 8
  }

  def feature_version, do: @version
  def feature_scales, do: @scales

  def tactical_vocab_nif, do: :erlang.nif_error(:nif_not_loaded)
  def strategic_vocab_nif, do: :erlang.nif_error(:nif_not_loaded)
  def pack_batch_nif(_kind, _frames), do: :erlang.nif_error(:nif_not_loaded)
  def tactical_init_frame_nif(_seed), do: :erlang.nif_error(:nif_not_loaded)

  def tactical_collect_seed_nif(_seed, _model_cfg_json, _weights, _search_cfg_json, _limit),
    do: :erlang.nif_error(:nif_not_loaded)

  def tactical_evaluate_seed_nif(
        _suite,
        _seed,
        _policy_mode,
        _model_cfg_json,
        _weights,
        _search_cfg_json,
        _limit
      ),
      do: :erlang.nif_error(:nif_not_loaded)

  def tactical_export_frames_nif, do: :erlang.nif_error(:nif_not_loaded)

  def strategic_collect_episode_nif(
        _recipe_json,
        _seed,
        _strategic_mode,
        _strategic_cfg_json,
        _strategic_weights,
        _tactical_cfg_json,
        _tactical_weights,
        _search_cfg_json,
        _limit,
        _combat_limit,
        _evaluation,
        _collect
      ),
      do: :erlang.nif_error(:nif_not_loaded)

  def strategic_export_frames_nif(_tactical_cfg_json, _tactical_weights),
    do: :erlang.nif_error(:nif_not_loaded)

  @doc "Returns the canonical static schema for `:tactical` or `:strategic`."
  def schema(:tactical) do
    {vocab_size, entries} = tactical_vocab_nif()
    build_schema(:tactical, vocab_size, entries)
  end

  def schema(:strategic) do
    {vocab_size, entries} = strategic_vocab_nif()
    build_schema(:strategic, vocab_size, entries)
  end

  defp build_schema(kind, vocab_size, entries) do
    %{
      kind: kind,
      version: @version,
      vocabulary: Map.new(entries),
      vocabulary_capacity: vocab_size,
      scales: @scales
    }
  end

  @doc "Packs a list of prepared frame maps/binaries into `Nx.Tensor` model inputs."
  def pack_batch(kind, frames) when kind in [:tactical, :strategic] do
    binaries = Enum.map(frames, &frame_binary/1)

    kind
    |> Atom.to_string()
    |> pack_batch_nif(binaries)
    |> Map.new(fn {name, {shape, type_str, bin}} ->
      type = if type_str == "s32", do: :s32, else: :f32
      tensor = bin |> Nx.from_binary(type) |> Nx.reshape(List.to_tuple(shape))
      {name, tensor}
    end)
  end

  @doc "Returns an initial prepared frame (`%{action_count, data}`) for model initialization."
  def tactical_init_frame(seed \\ 1) do
    {action_count, data} = tactical_init_frame_nif(seed)
    %{action_count: action_count, data: data}
  end

  @doc "Serializes `Axon.ModelState` parameters and config for passing to `spire_nif`."
  def serialize_model(parameters, config, value_layer \\ "combat_value") do
    %{"width" => width, "heads" => heads} = config
    layers = Map.get(config, "layers", 1)
    vocab_size = elem(Nx.shape(parameters.data["mechanics_tags"]["kernel"]), 0)

    cfg_json =
      JSON.encode!(%{
        width: width,
        heads: heads,
        layers: layers,
        vocab_size: vocab_size
      })

    weights =
      parameters
      |> Graph.parameters(value_layer)
      |> Enum.map(&elem(&1, 3))
      |> IO.iodata_to_binary()

    {cfg_json, weights}
  end

  def frame_binary(%{data: data}) when is_binary(data), do: data
  def frame_binary(data) when is_binary(data), do: data
end
