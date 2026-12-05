defmodule SpireML.Export.Graph do
  @moduledoc false
  alias SpireML.Export.ONNX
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

  def encode(parameters, width, heads, layers) do
    value_name =
      if Enum.any?(parameters, &match?({"run_value.kernel", _, _, _}, &1)),
        do: "run_value",
        else: "combat_value"

    constants = [
      int("flatten_tags", [0, 24]),
      int("start", [0]),
      int("end_axis", [2_147_483_647]),
      int("rows_axis", [0]),
      int("entities_axis", [1]),
      int("last_axis", [-1]),
      int("actor_axis", [2]),
      int("attention_mask_axes", [1, 2]),
      int("one_dim", [1]),
      int("pool_width", [div(width, 2)]),
      int("board_width", [2 * width]),
      int("width", [width]),
      int("head_shape", [0, 0, heads, div(width, heads)]),
      int("merge_heads", [0, -1, width]),
      int("merge_joins", [0, 0, 3 * width]),
      {"slot_zero", "int64", [], <<0::little-64>>},
      float("zero", 0.0),
      float("one", 1.0),
      float("low", -10.0),
      float("high", 10.0),
      float("epsilon", 1.0e-9),
      float("rms_epsilon", 1.0e-6),
      float("masked", -1.0e9),
      float("scale", :math.sqrt(div(width, heads))),
      {"owner_zero", "int32", [], <<0::little-32>>}
    ]

    {blocks, board} = Enum.map_reduce(1..layers, "entities", &block/2)

    nodes =
      mechanics() ++
        dense("entities", "entity_inputs", :tanh) ++
        List.flatten(blocks) ++ state(board, value_name) ++ actions(board)

    ONNX.encode(nodes, constants ++ parameters, inputs(), outputs(value_name))
  end

  defp mechanics do
    [
      op("Gather", "tag_embeddings", ~w(mechanics_tags.kernel tokens), axis: 0),
      op("Reshape", "categories", ~w(tag_embeddings flatten_tags)),
      op("Concat", "mechanics_inputs", ~w(categories token_numbers), axis: 1)
    ] ++
      dense("mechanics_tokens", "mechanics_inputs", :tanh) ++
      dense("mechanics_scores", "mechanics_tokens") ++
      [
        op("Clip", "bounded_scores", ~w(mechanics_scores low high)),
        op("Exp", "token_weights", ~w(bounded_scores)),
        op("Mul", "weighted_tokens", ~w(mechanics_tokens token_weights)),
        op("Concat", "owners", ~w(entity_owners action_owners), axis: 1),
        op("Shape", "owners_shape", ~w(owners)),
        op("ReduceProd", "owner_slots_without_sink", ~w(owners_shape rows_axis)),
        op("Add", "owner_slots", ~w(owner_slots_without_sink one_dim)),
        op("Concat", "sum_shape", ~w(owner_slots pool_width), axis: 0),
        op("Concat", "total_shape", ~w(owner_slots one_dim), axis: 0),
        op("Expand", "zero_sums", ~w(zero sum_shape)),
        op("Expand", "zero_totals", ~w(zero total_shape)),
        op("Cast", "scatter_indices", ~w(token_owners), to: 7),
        op("ScatterND", "sums", ~w(zero_sums scatter_indices weighted_tokens), reduction: "add"),
        op("ScatterND", "totals", ~w(zero_totals scatter_indices token_weights),
          reduction: "add"
        ),
        op("Max", "safe_totals", ~w(totals epsilon)),
        op("Div", "all_pooled", ~w(sums safe_totals)),
        op("Gather", "gathered", ~w(all_pooled owners), axis: 0),
        op("Equal", "owner_is_sink", ~w(owners owner_zero)),
        op("Unsqueeze", "sink_mask", ~w(owner_is_sink last_axis)),
        op("Where", "mechanics_pool", ~w(sink_mask zero gathered)),
        op("Shape", "entity_count", ~w(entity_owners), start: 1, end: 2),
        op("Slice", "board_mechanics", ~w(mechanics_pool start entity_count entities_axis)),
        op("Slice", "action_mechanics", ~w(mechanics_pool entity_count end_axis entities_axis)),
        op("Concat", "entity_inputs", ~w(board_mechanics entity_fields), axis: 2)
      ]
  end

  defp block(layer, input) do
    prefix = "board_#{layer}"
    n = fn suffix -> prefix <> "_" <> suffix end
    norm = n.("attention_norm")

    projections =
      Enum.flat_map(~w(query key value), fn kind ->
        name = n.(kind)

        dense(name, norm) ++
          [
            op("Reshape", name <> "_heads", [name, "head_shape"]),
            op("Transpose", name <> "_by_head", [name <> "_heads"], perm: [0, 2, 1, 3])
          ]
      end)

    residual = n.("residual")
    ffn_norm = n.("ffn_norm")
    result = n.("hidden")

    nodes =
      rms(norm, input) ++
        projections ++
        [
          op("Transpose", n.("key_dot"), [n.("key_by_head")], perm: [0, 1, 3, 2]),
          op("MatMul", n.("dot"), [n.("query_by_head"), n.("key_dot")]),
          op("Div", n.("scores"), [n.("dot"), "scale"]),
          op("Unsqueeze", n.("mask"), ~w(entity_mask attention_mask_axes)),
          op("Cast", n.("live"), [n.("mask")], to: 9),
          op("Where", n.("masked"), [n.("live"), n.("scores"), "masked"]),
          op("Softmax", n.("weights"), [n.("masked")], axis: 3),
          op("Mul", n.("live_weights"), [n.("weights"), n.("mask")]),
          op("MatMul", n.("attended_heads"), [n.("live_weights"), n.("value_by_head")]),
          op("Transpose", n.("merged"), [n.("attended_heads")], perm: [0, 2, 1, 3]),
          op("Reshape", n.("attended"), [n.("merged"), "merge_heads"])
        ] ++
        dense(n.("output"), n.("attended")) ++
        [op("Add", residual, [input, n.("output")])] ++
        rms(ffn_norm, residual) ++
        dense(n.("ffn"), ffn_norm, :tanh) ++ [op("Add", result, [residual, n.("ffn")])]

    {nodes, result}
  end

  defp rms(name, input) do
    [
      op("Mul", name <> "_square", [input, input]),
      op("ReduceMean", name <> "_mean", [name <> "_square", "last_axis"], keepdims: 1),
      op("Add", name <> "_safe", [name <> "_mean", "rms_epsilon"]),
      op("Sqrt", name <> "_denom", [name <> "_safe"]),
      op("Div", name <> "_scaled", [input, name <> "_denom"]),
      op("Mul", name, [name <> "_scaled", name <> ".gamma"])
    ]
  end

  defp state(board, value_name) do
    [
      op("Unsqueeze", "live_entities", ~w(entity_mask last_axis)),
      op("Mul", "live_features", [board, "live_entities"]),
      op("ReduceSum", "live_count", ~w(live_entities entities_axis), keepdims: 0),
      op("Max", "safe_live_count", ~w(live_count one)),
      op("ReduceSum", "state_sum", ~w(live_features entities_axis), keepdims: 0),
      op("Div", "state_mean", ~w(state_sum safe_live_count)),
      op("Gather", "state_context", [board, "slot_zero"], axis: 1),
      op("Concat", "board_pool", ~w(state_mean state_context), axis: 1)
    ] ++
      dense(value_name <> "_hidden", "board_pool", :tanh) ++
      dense(value_name, value_name <> "_hidden", nil, "raw_values") ++
      [op("Sigmoid", value_name, ~w(raw_values))]
  end

  defp actions(board) do
    [
      op("Einsum", "incidence", ["action_joins", board], equation: "baec,bew->bacw"),
      op("Reshape", "incidence_pool", ~w(incidence merge_joins)),
      op("Shape", "actor_idx_shape", ~w(actor_entity_idx)),
      op("Concat", "actor_hidden_shape", ~w(actor_idx_shape width), axis: 0),
      op("Cast", "actor_idx_i64", ~w(actor_entity_idx), to: 7),
      op("Unsqueeze", "actor_idx_tail", ~w(actor_idx_i64 last_axis)),
      op("Expand", "actor_indices", ~w(actor_idx_tail actor_hidden_shape)),
      op("GatherElements", "actors", [board, "actor_indices"], axis: 1),
      op("Unsqueeze", "actors_by_action", ~w(actors entities_axis)),
      op("Shape", "delta_prefix", ~w(actor_deltas), end: 3),
      op("Concat", "actor_action_shape", ~w(delta_prefix width), axis: 0),
      op("Expand", "actors_expanded", ~w(actors_by_action actor_action_shape)),
      op("Concat", "actor_inputs", ~w(actors_expanded actor_deltas), axis: 3)
    ] ++
      dense("actor_effects", "actor_inputs", :tanh) ++
      [
        op("Unsqueeze", "actor_mask_by_action", ~w(actor_mask entities_axis)),
        op("Mul", "live_effects", ~w(actor_affected actor_mask_by_action)),
        op("Unsqueeze", "effect_mask", ~w(live_effects last_axis)),
        op("Mul", "masked_effects", ~w(actor_effects effect_mask)),
        op("ReduceSum", "actor_effect_pool", ~w(masked_effects actor_axis), keepdims: 0),
        op("Shape", "policy_shape", ~w(legal_mask)),
        op("Concat", "board_action_shape", ~w(policy_shape board_width), axis: 0),
        op("Unsqueeze", "board_for_actions", ~w(board_pool entities_axis)),
        op("Expand", "board_expanded", ~w(board_for_actions board_action_shape)),
        op(
          "Concat",
          "action_inputs",
          ~w(board_expanded incidence_pool actor_effect_pool action_mechanics action_scalars),
          axis: 2
        )
      ] ++
      dense("action_features", "action_inputs", :tanh) ++
      dense("policy_logits", "action_features", nil, "raw_logits") ++
      [
        op("Reshape", "unmasked_logits", ~w(raw_logits policy_shape)),
        op("Cast", "legal_actions", ~w(legal_mask), to: 9),
        op("Where", "policy_logits", ~w(legal_actions unmasked_logits masked))
      ]
  end

  defp dense(name, input, activation \\ nil, output \\ nil) do
    output = output || name
    bias = if activation, do: output <> "_preactivation", else: output

    [
      op("MatMul", output <> "_product", [input, name <> ".kernel"]),
      op("Add", bias, [output <> "_product", name <> ".bias"])
    ] ++ if(activation == :tanh, do: [op("Tanh", output, [bias])], else: [])
  end

  defp op(kind, output, inputs, attrs \\ []), do: {kind, output, inputs, attrs}

  defp int(name, values),
    do: {name, "int64", [length(values)], for(n <- values, into: <<>>, do: <<n::little-64>>)}

  defp float(name, value), do: {name, "float32", [], <<value::float-little-32>>}
end
