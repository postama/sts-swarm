defmodule SpireML.Export.Graph do
  @moduledoc false
  alias SpireML.Export.ONNX

  def inputs do
    Map.new(SpireML.Encoder.input_shapes(), fn {name, shape} ->
      dimensions =
        case name do
          "tokens" -> ["tokens", 3]
          "token_numbers" -> ["tokens", elem(shape, 1)]
          "token_owners" -> ["tokens", 1]
          "action" -> ["rows", 3]
          _ -> ["rows", "entities" | Enum.drop(Tuple.to_list(shape), 2)]
        end

      type = if name in ~w(tokens token_owners entity_owners), do: "int32", else: "float32"
      {name, %{type: type, shape: dimensions}}
    end)
    |> Map.put("legal_mask", %{type: "float32", shape: ["batch", "actions"]})
  end

  def outputs do
    %{
      "policy_logits" => %{type: "float32", shape: ["batch", "actions"]},
      "combat_value" => %{type: "float32", shape: ["batch", 2]}
    }
  end

  def parameters(%Axon.ModelState{data: data}, value_name \\ "combat_value") do
    layers = ~w(mechanics_tags mechanics_tokens mechanics_scores entities query key value
                attention_output feed_forward prediction_features policy_logits) ++ [value_name]

    for layer <- layers, {name, tensor} <- Enum.sort(Map.fetch!(data, layer)) do
      tensor = Nx.as_type(tensor, :f32)
      {layer <> "." <> name, "float32", Tuple.to_list(Nx.shape(tensor)), Nx.to_binary(tensor)}
    end
  end

  def encode(parameters, width, heads) do
    constants = [
      int("flatten_tags", [0, 24]),
      int("rows_axis", [0]),
      int("entities_axis", [1]),
      int("last_axis", [2]),
      int("attention_mask_axes", [1, 2]),
      int("one_dim", [1]),
      int("two_dim", [2]),
      int("pool_width", [div(width, 2)]),
      int("head_shape", [0, 0, heads, div(width, heads)]),
      int("merge_heads", [0, -1, width]),
      float("zero", 0.0),
      float("one", 1.0),
      float("low", -10.0),
      float("high", 10.0),
      float("epsilon", 1.0e-9),
      float("masked", -1.0e9),
      float("scale", :math.sqrt(div(width, heads))),
      {"owner_zero", "int32", [], <<0::little-32>>}
    ]

    nodes =
      mechanics() ++ entities() ++ state() ++ policy_value()

    ONNX.encode(nodes, constants ++ parameters, inputs(), outputs())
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
        op("Shape", "owners_shape", ~w(entity_owners)),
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
        op("Gather", "gathered", ~w(all_pooled entity_owners), axis: 0),
        op("Equal", "owner_is_sink", ~w(entity_owners owner_zero)),
        op("Unsqueeze", "sink_mask", ~w(owner_is_sink last_axis)),
        op("Where", "mechanics_pool", ~w(sink_mask zero gathered))
      ]
  end

  defp entities do
    [op("Concat", "entity_inputs", ~w(mechanics_pool entity_fields joins), axis: 2)] ++
      dense("entities", "entity_inputs", :tanh) ++
      Enum.flat_map(~w(query key value), fn name ->
        dense(name, "entities") ++
          [
            op("Reshape", name <> "_heads", [name, "head_shape"]),
            op("Transpose", name <> "_by_head", [name <> "_heads"], perm: [0, 2, 1, 3])
          ]
      end) ++
      [
        op("Transpose", "key_for_dot", ~w(key_by_head), perm: [0, 1, 3, 2]),
        op("MatMul", "dot_scores", ~w(query_by_head key_for_dot)),
        op("Div", "attention_scores", ~w(dot_scores scale)),
        op("Unsqueeze", "attention_mask", ~w(entity_mask attention_mask_axes)),
        op("Cast", "live_keys", ~w(attention_mask), to: 9),
        op("Where", "masked_scores", ~w(live_keys attention_scores masked)),
        op("Softmax", "attention_weights", ~w(masked_scores), axis: 3),
        op("Mul", "live_weights", ~w(attention_weights attention_mask)),
        op("MatMul", "attended_heads", ~w(live_weights value_by_head)),
        op("Transpose", "attended_entities", ~w(attended_heads), perm: [0, 2, 1, 3]),
        op("Reshape", "attended", ~w(attended_entities merge_heads))
      ] ++
      dense("attention_output", "attended") ++
      [op("Add", "attention_residual", ~w(entities attention_output))] ++
      dense("feed_forward", "attention_residual", :tanh) ++
      [op("Add", "contextual_entities", ~w(attention_residual feed_forward))]
  end

  defp state do
    [
      op("Unsqueeze", "live_entities", ~w(entity_mask last_axis)),
      op("Mul", "live_features", ~w(contextual_entities live_entities)),
      op("ReduceSum", "live_count", ~w(live_entities entities_axis), keepdims: 0),
      op("Max", "safe_live_count", ~w(live_count one)),
      op("ReduceSum", "state_sum", ~w(live_features entities_axis), keepdims: 0),
      op("Div", "state_mean", ~w(state_sum safe_live_count)),
      op("Gather", "source_join", ~w(joins rows_axis), axis: 2),
      op("Gather", "target_join", ~w(joins entities_axis), axis: 2),
      op("Mul", "source_features", ~w(live_features source_join)),
      op("Mul", "target_features", ~w(live_features target_join)),
      op("ReduceSum", "source_sum", ~w(source_features entities_axis), keepdims: 0),
      op("ReduceSum", "target_sum", ~w(target_features entities_axis), keepdims: 0),
      op("Concat", "state_pool", ~w(state_mean source_sum target_sum), axis: 1),
      op("Concat", "prediction_inputs", ~w(state_pool action), axis: 1)
    ] ++ dense("prediction_features", "prediction_inputs", :tanh)
  end

  defp policy_value do
    dense("policy_logits", "prediction_features", nil, "raw_logits") ++
      dense("combat_value", "prediction_features", nil, "raw_values") ++
      [
        op("Shape", "policy_shape", ~w(legal_mask)),
        op("Reshape", "unmasked_logits", ~w(raw_logits policy_shape)),
        op("Cast", "legal_actions", ~w(legal_mask), to: 9),
        op("Where", "policy_logits", ~w(legal_actions unmasked_logits masked)),
        op("Concat", "value_shape", ~w(policy_shape two_dim), axis: 0),
        op("Reshape", "action_values", ~w(raw_values value_shape)),
        op("Unsqueeze", "value_mask", ~w(legal_mask last_axis)),
        op("Mul", "legal_values", ~w(action_values value_mask)),
        op("ReduceSum", "value_sum", ~w(legal_values entities_axis), keepdims: 0),
        op("ReduceSum", "legal_count", ~w(value_mask entities_axis), keepdims: 0),
        op("Max", "safe_legal_count", ~w(legal_count one)),
        op("Div", "mean_value", ~w(value_sum safe_legal_count)),
        op("Sigmoid", "combat_value", ~w(mean_value))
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
