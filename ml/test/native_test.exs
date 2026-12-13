defmodule SpireML.NativeTest do
  use ExUnit.Case, async: true

  alias SpireML.Native
  alias SpireML.Tactical.Model

  test "loads static vocabularies and packs tactical frame into Nx tensors" do
    tactical = Native.schema(:tactical)
    strategic = Native.schema(:strategic)

    assert tactical.version == 3
    assert tactical.vocabulary_capacity == map_size(tactical.vocabulary) + 2
    assert strategic.vocabulary_capacity == map_size(strategic.vocabulary) + 2

    frame = Native.tactical_init_frame(1)
    assert frame.action_count > 0
    assert is_binary(frame.data)

    inputs = Native.pack_batch(:tactical, [frame])
    assert map_size(inputs) == 14
    assert Nx.type(inputs["tokens"]) == {:s, 32}
    assert Nx.type(inputs["entity_fields"]) == {:f, 32}
    assert elem(Nx.shape(inputs["legal_mask"]), 0) == 1
    assert elem(Nx.shape(inputs["legal_mask"]), 1) == frame.action_count
  end

  test "runs tactical evaluation and model weight round-trip through spire_nif" do
    rows =
      Native.tactical_evaluate_seed_nif("lethal", 1, "greedy", "{}", <<>>, "{}", 30)

    assert length(rows) == 2
    assert Enum.all?(rows, & &1.won)
    assert Enum.all?(rows, & &1.success)

    schema = Native.schema(:tactical)
    frame = Native.tactical_init_frame(1)
    config = %{"width" => 8, "heads" => 2, "layers" => 1}
    inputs = Native.pack_batch(:tactical, [frame])
    network = Model.build(schema, config)
    {init, _predict} = Axon.build(network)
    params = init.(inputs, Axon.ModelState.empty())

    {cfg_json, weights} = Native.serialize_model(params, config)
    search_json = JSON.encode!(%{simulations: 4, depth: 6, exploration: 1.4})

    mcts_rows =
      Native.tactical_evaluate_seed_nif("lethal", 1, "mcts", cfg_json, weights, search_json, 30)

    assert length(mcts_rows) == 2

    export_frames = Native.tactical_export_frames_nif()
    assert length(export_frames) == 4
    assert Enum.map(export_frames, & &1.character) == ["ironclad", "silent", "defect", "watcher"]
  end
end
