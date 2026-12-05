defmodule SpireML.Model do
  @moduledoc "Shared token pooling and a board encoder with a factorized action head."
  import Nx.Defn
  alias Axon.Activations
  alias SpireML.Encoder

  def build(kind, schema, config) do
    {_board, action, _legal} = features(kind, schema, Map.put(config, "cross_attention", false))

    action
    |> Axon.nx(fn x -> x |> Nx.slice_along_axis(0, 1, axis: 1) |> Nx.squeeze(axes: [1]) end)
    |> Axon.dense(5, name: "outcomes")
  end

  @doc false
  def features(kind, %{version: version} = schema, %{"width" => width, "heads" => heads} = config) do
    unless version == SpireTactical.Features.version(),
      do: raise(ArgumentError, "model requires feature schema version 3")

    layers = Map.get(config, "layers", 1)
    cross_attention = Map.get(config, "cross_attention", true)

    unless width >= 2 and heads > 0 and rem(width, heads) == 0 and
             is_integer(layers) and layers > 0 and is_boolean(cross_attention),
           do: raise(ArgumentError, "invalid model width, heads, layers, or cross_attention")

    inputs =
      Map.new(Encoder.input_shapes(), fn {name, shape} ->
        {name, Axon.input(name, shape: shape)}
      end)

    pooled = mechanics(kind, schema, width, inputs)
    board_owners = inputs["entity_owners"]
    board_mask = inputs["entity_mask"]

    entities =
      Axon.layer(&board_mechanics/3, [pooled, board_owners], name: "board_mechanics")
      |> Axon.concatenate(inputs["entity_fields"])
      |> Axon.dense(width, activation: :tanh, name: "entities")

    entities =
      if kind == :attention do
        Enum.reduce(1..layers, entities, fn layer, hidden ->
          name = "board_#{layer}"
          normalized = rms_norm(hidden, width, name <> "_attention_norm")
          attention(hidden, normalized, normalized, board_mask, nil, heads, width, name)
        end)
      else
        entities
      end

    board = Axon.layer(&board_pool/3, [entities, board_mask], name: "board_pool")

    joins =
      Axon.layer(&incidence_pool/3, [entities, inputs["action_joins"]], name: "incidence_pool")

    effects = actor_effects(entities, inputs, width)

    action_mechanics =
      Axon.layer(&action_mechanics/3, [pooled, board_owners], name: "action_mechanics")

    board_per_action =
      Axon.layer(&broadcast_board/3, [board, inputs["legal_mask"]], name: "board_per_action")

    actions =
      Axon.concatenate([
        board_per_action,
        joins,
        effects,
        action_mechanics,
        inputs["action_scalars"]
      ])
      |> Axon.dense(width, activation: :tanh, name: "action_features")

    actions =
      if cross_attention do
        query = rms_norm(actions, width, "cross_action_norm")
        memory = rms_norm(entities, width, "cross_board_norm")
        bias = Axon.dense(inputs["action_joins"], heads, use_bias: false, name: "cross_join_bias")
        attention(actions, query, memory, board_mask, bias, heads, width, "cross")
      else
        actions
      end

    {board, actions, inputs["legal_mask"]}
  end

  defp mechanics(kind, schema, width, inputs) do
    vocabulary_size = Map.get(schema, :vocabulary_capacity, map_size(schema.vocabulary) + 2)

    tags =
      inputs["tokens"]
      |> Axon.embedding(vocabulary_size, 8, name: "mechanics_tags")
      |> Axon.nx(fn embedded ->
        {tokens, categories, width} = Nx.shape(embedded)
        Nx.reshape(embedded, {tokens, categories * width})
      end)

    tokens =
      Axon.concatenate(tags, inputs["token_numbers"])
      |> Axon.dense(div(width, 2), activation: :tanh, name: "mechanics_tokens")

    owners = Axon.concatenate(inputs["entity_owners"], inputs["action_owners"])

    weights =
      case kind do
        :attention ->
          tokens
          |> Axon.dense(1, name: "mechanics_scores")
          |> Axon.nx(fn scores -> Nx.exp(Nx.clip(scores, -10, 10)) end)

        :pooled ->
          Axon.nx(tokens, fn embeddings -> Nx.broadcast(1.0, {Nx.axis_size(embeddings, 0), 1}) end)
      end

    Axon.layer(&segmented_pool/5, [tokens, weights, inputs["token_owners"], owners],
      name: "mechanics_pool"
    )
  end

  defnp segmented_pool(tokens, weights, owners, groups, _opts) do
    {batch, slots} = Nx.shape(groups)
    {_tokens, width} = Nx.shape(tokens)
    capacity = batch * slots + 1

    sums = Nx.indexed_add(Nx.broadcast(0.0, {capacity, width}), owners, tokens * weights)
    totals = Nx.indexed_add(Nx.broadcast(0.0, {capacity, 1}), owners, weights)
    gathered = Nx.take(sums / Nx.max(totals, 1.0e-9), groups, axis: 0)
    live = Nx.broadcast(Nx.new_axis(groups != 0, 2), Nx.shape(gathered))
    Nx.select(live, gathered, 0.0)
  end

  defnp(board_mechanics(pooled, board, _opts),
    do: Nx.slice_along_axis(pooled, 0, Nx.axis_size(board, 1), axis: 1)
  )

  defnp action_mechanics(pooled, board, _opts) do
    entities = Nx.axis_size(board, 1)
    Nx.slice_along_axis(pooled, entities, Nx.axis_size(pooled, 1) - entities, axis: 1)
  end

  defp rms_norm(input, width, name) do
    gamma = Axon.param("gamma", {width}, initializer: :ones)
    Axon.layer(&rms/3, [input, gamma], name: name, op_name: :rms_norm)
  end

  defnp rms(input, gamma, _opts) do
    input / Nx.sqrt(Nx.mean(input * input, axes: [-1], keep_axes: true) + 1.0e-6) * gamma
  end

  defp attention(residual, queries, memory, mask, bias, heads, width, name) do
    query = Axon.dense(queries, width, name: name <> "_query")
    key = Axon.dense(memory, width, name: name <> "_key")
    value = Axon.dense(memory, width, name: name <> "_value")

    attended =
      if bias do
        Axon.layer(&cross_attention/6, [query, key, value, mask, bias],
          heads: heads,
          name: name <> "_attention"
        )
      else
        Axon.layer(&self_attention/5, [query, key, value, mask],
          heads: heads,
          name: name <> "_attention"
        )
      end

    attended = attended |> Axon.dense(width, name: name <> "_output") |> Axon.add(residual)

    feed_forward =
      attended
      |> rms_norm(width, name <> "_ffn_norm")
      |> Axon.dense(width, activation: :tanh, name: name <> "_ffn")

    Axon.add(attended, feed_forward)
  end

  defnp(self_attention(query, key, value, mask, opts),
    do: attend(query, key, value, mask, 0.0, opts[:heads])
  )

  defnp(cross_attention(query, key, value, mask, bias, opts),
    do: attend(query, key, value, mask, Nx.transpose(bias, axes: [0, 3, 1, 2]), opts[:heads])
  )

  defnp attend(query, key, value, mask, bias, head_count) do
    {batch, queries, width} = Nx.shape(query)
    depth = div(width, head_count)
    query = heads(query, head_count, depth)
    key = heads(key, head_count, depth)
    value = heads(value, head_count, depth)
    scores = Nx.dot(query, [3], [0, 1], key, [3], [0, 1]) / Nx.sqrt(depth) + bias
    mask = mask |> Nx.new_axis(1) |> Nx.new_axis(2) |> Nx.broadcast(Nx.shape(scores))
    weights = Activations.softmax(Nx.select(mask != 0, scores, -1.0e9), axis: 3) * mask
    attended = Nx.dot(weights, [3], [0, 1], value, [2], [0, 1])
    attended |> Nx.transpose(axes: [0, 2, 1, 3]) |> Nx.reshape({batch, queries, width})
  end

  defnp heads(input, heads, depth) do
    {batch, items, _width} = Nx.shape(input)
    input |> Nx.reshape({batch, items, heads, depth}) |> Nx.transpose(axes: [0, 2, 1, 3])
  end

  defnp board_pool(entities, mask, _opts) do
    live = Nx.new_axis(mask, 2)
    mean = Nx.sum(entities * live, axes: [1]) / Nx.max(1, Nx.sum(live, axes: [1]))
    context = entities |> Nx.slice_along_axis(0, 1, axis: 1) |> Nx.squeeze(axes: [1])
    Nx.concatenate([mean, context], axis: 1)
  end

  defnp incidence_pool(entities, joins, _opts) do
    {batch, actions, _entities, channels} = Nx.shape(joins)
    width = Nx.axis_size(entities, 2)

    joins
    |> Nx.dot([2], [0], entities, [1], [0])
    |> Nx.reshape({batch, actions, channels * width})
  end

  defp actor_effects(entities, inputs, width) do
    updates =
      Axon.layer(
        &actor_inputs/4,
        [entities, inputs["actor_entity_idx"], inputs["actor_deltas"]],
        name: "actor_inputs"
      )
      |> Axon.dense(width, activation: :tanh, name: "actor_effects")

    Axon.layer(&sum_effects/4, [updates, inputs["actor_mask"], inputs["actor_affected"]],
      name: "actor_effect_pool"
    )
  end

  defnp actor_inputs(entities, indices, deltas, _opts) do
    {batch, actions, actors, _} = Nx.shape(deltas)
    {_, entity_count, width} = Nx.shape(entities)
    offsets = Nx.iota({batch, 1}, axis: 0) * entity_count

    hidden =
      entities
      |> Nx.reshape({batch * entity_count, width})
      |> Nx.take(indices + offsets, axis: 0)
      |> Nx.new_axis(1)
      |> Nx.broadcast({batch, actions, actors, width})

    Nx.concatenate([hidden, deltas], axis: 3)
  end

  defnp sum_effects(updates, actor_mask, affected, _opts) do
    live = (Nx.new_axis(actor_mask, 1) * affected) |> Nx.new_axis(3)
    Nx.sum(updates * live, axes: [2])
  end

  defnp broadcast_board(board, legal, _opts) do
    {batch, actions} = Nx.shape(legal)
    board |> Nx.new_axis(1) |> Nx.broadcast({batch, actions, Nx.axis_size(board, 1)})
  end

  defn loss(labels, predictions) do
    actual_deltas = Nx.slice_along_axis(labels, 0, 4, axis: 1)
    deltas = Nx.slice_along_axis(predictions, 0, 4, axis: 1)
    actual_defeat = Nx.slice_along_axis(labels, 4, 1, axis: 1)
    defeat_logit = Nx.slice_along_axis(predictions, 4, 1, axis: 1)

    Nx.mean(Nx.abs(actual_deltas - deltas)) +
      0.2 *
        Nx.mean(
          Nx.max(defeat_logit, 0) - defeat_logit * actual_defeat +
            Nx.log1p(Nx.exp(-Nx.abs(defeat_logit)))
        )
  end
end
