defmodule SpireML.Export.Graph do
  @moduledoc false
  alias SpireTactical.Features

  def inputs do
    for {name, shape} <- SpireML.Encoder.input_shapes(), into: %{} do
      axes =
        case name do
          name when name in ~w(tokens token_numbers token_owners) -> ["tokens"]
          name when name in ~w(entity_fields entity_mask entity_owners) -> ["batch", "entities"]
          name when name in ~w(actor_entity_idx actor_mask) -> ["batch", "actors"]
          "action_joins" -> ["batch", "actions", "entities"]
          name when name in ~w(actor_deltas actor_affected) -> ["batch", "actions", "actors"]
          _ -> ["batch", "actions"]
        end

      type = if Features.index_input?(name), do: "int32", else: "float32"
      {name, %{type: type, shape: axes ++ Enum.drop(Tuple.to_list(shape), length(axes))}}
    end
  end

  def outputs(value_name \\ "combat_value") do
    %{
      "policy_logits" => %{type: "float32", shape: ["batch", "actions"]},
      value_name => %{type: "float32", shape: ["batch", 2]}
    }
  end

  # The wire order is mechanics, entity projection, board blocks in increasing
  # layer order, the action branch, and the value branch. Within each layer
  # parameter names sort lexically (bias before kernel, or the sole gamma).
  def parameters(%Axon.ModelState{data: data}, value_name \\ "combat_value") do
    count = Enum.count(Map.keys(data), &Regex.match?(~r/^board_[0-9]+_query$/, &1))

    board =
      Enum.flat_map(1..count, fn n ->
        Enum.map(~w(attention_norm query key value output ffn_norm ffn), &"board_#{n}_#{&1}")
      end)

    layers =
      ~w(mechanics_tags mechanics_tokens mechanics_scores entities) ++
        board ++
        ~w(actor_effects action_features policy_logits) ++ [value_name <> "_hidden", value_name]

    for layer <- layers, {name, tensor} <- Enum.sort(Map.fetch!(data, layer)) do
      tensor = Nx.as_type(tensor, :f32)
      {layer <> "." <> name, "float32", Tuple.to_list(Nx.shape(tensor)), Nx.to_binary(tensor)}
    end
  end
end
