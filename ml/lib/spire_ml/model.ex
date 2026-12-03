defmodule SpireML.Model do
  @moduledoc "A shared mechanics encoder with masked token pooling and contextual entity attention."
  import Nx.Defn
  alias Axon.Activations
  alias SpireML.Encoder

  def build(kind, schema, config) do
    kind
    |> features(schema, config)
    |> Axon.dense(5, name: "outcomes")
  end

  @doc false
  def features(kind, schema, %{"width" => width, "heads" => heads}) do
    unless width > 0 and heads > 0 and rem(width, heads) == 0,
      do: raise(ArgumentError, "attention width must be divisible by the number of heads")

    inputs =
      Map.new(Encoder.input_shapes(), fn {name, shape} ->
        {name, Axon.input(name, shape: shape)}
      end)

    vocabulary_size = Map.get(schema, :vocabulary_capacity, map_size(schema.vocabulary) + 2)

    tags =
      inputs["tokens"]
      |> Axon.embedding(vocabulary_size, 8, name: "mechanics_tags")
      |> then(
        &Axon.layer(fn x, opts -> flatten_categories(x, opts) end, [&1],
          name: "flatten_categories"
        )
      )

    tokens =
      Axon.concatenate(tags, inputs["token_numbers"])
      |> Axon.dense(div(width, 2), activation: :tanh, name: "mechanics_tokens")

    mechanics =
      case kind do
        :attention ->
          scores = Axon.dense(tokens, 1, name: "mechanics_scores")

          Axon.layer(
            &token_attention/5,
            [tokens, scores, inputs["token_owners"], inputs["entity_owners"]],
            name: "mechanics_pool"
          )

        :pooled ->
          Axon.layer(&token_mean/4, [tokens, inputs["token_owners"], inputs["entity_owners"]],
            name: "mechanics_pool"
          )
      end

    entities =
      Axon.concatenate([mechanics, inputs["entity_fields"], inputs["joins"]])
      |> Axon.dense(width, activation: :tanh, name: "entities")

    entities = contextualize(kind, entities, inputs["entity_mask"], heads, width)

    state =
      Axon.layer(&state_pool/4, [entities, inputs["entity_mask"], inputs["joins"]],
        name: "state_pool"
      )

    Axon.concatenate(state, inputs["action"])
    |> Axon.dense(width, activation: :tanh, name: "prediction_features")
  end

  defp contextualize(:pooled, entities, _mask, _heads, _width), do: entities

  defp contextualize(:attention, entities, mask, heads, width) do
    query = Axon.dense(entities, width, name: "query")
    key = Axon.dense(entities, width, name: "key")
    value = Axon.dense(entities, width, name: "value")

    attended =
      Axon.layer(&entity_attention/5, [query, key, value, mask], heads: heads, name: "attention")

    attended = attended |> Axon.dense(width, name: "attention_output") |> Axon.add(entities)
    residual = attended |> Axon.dense(width, activation: :tanh, name: "feed_forward")
    Axon.add(attended, residual)
  end

  defnp flatten_categories(embedded, _opts) do
    {tokens, categories, width} = Nx.shape(embedded)
    Nx.reshape(embedded, {tokens, categories * width})
  end

  defnp token_attention(tokens, scores, owners, entity_owners, _opts) do
    # Bounded logits give a stable segment-wise softmax without a scatter-max.
    segmented_pool(tokens, Nx.exp(Nx.clip(scores, -10, 10)), owners, entity_owners)
  end

  defnp token_mean(tokens, owners, entity_owners, _opts) do
    {count, _width} = Nx.shape(tokens)
    segmented_pool(tokens, Nx.broadcast(1.0, {count, 1}), owners, entity_owners)
  end

  defnp segmented_pool(tokens, weights, owners, entity_owners) do
    {batch, entity_count} = Nx.shape(entity_owners)
    {_tokens, width} = Nx.shape(tokens)

    sums =
      Nx.indexed_add(
        Nx.broadcast(0.0, {batch * entity_count + 1, width}),
        owners,
        tokens * weights
      )

    totals = Nx.indexed_add(Nx.broadcast(0.0, {batch * entity_count + 1, 1}), owners, weights)

    pooled = sums / Nx.max(totals, 1.0e-9)
    gathered = Nx.take(pooled, entity_owners, axis: 0)
    Nx.select(Nx.broadcast(Nx.new_axis(entity_owners != 0, 2), Nx.shape(gathered)), gathered, 0.0)
  end

  defnp entity_attention(query, key, value, mask, opts) do
    {batch, entities, width} = Nx.shape(query)
    heads = opts[:heads]
    depth = div(width, heads)
    query = heads(query, heads, depth)
    key = heads(key, heads, depth)
    value = heads(value, heads, depth)
    scores = Nx.dot(query, [3], [0, 1], key, [3], [0, 1]) / Nx.sqrt(depth)
    mask = mask |> Nx.new_axis(1) |> Nx.new_axis(2) |> Nx.broadcast(Nx.shape(scores))
    weights = masked_softmax(scores, mask, axis: 3)
    attended = Nx.dot(weights, [3], [0, 1], value, [2], [0, 1])
    attended |> Nx.transpose(axes: [0, 2, 1, 3]) |> Nx.reshape({batch, entities, width})
  end

  defnp heads(input, heads, depth) do
    {batch, entities, _width} = Nx.shape(input)
    input |> Nx.reshape({batch, entities, heads, depth}) |> Nx.transpose(axes: [0, 2, 1, 3])
  end

  defnp masked_softmax(scores, mask, opts) do
    weights =
      Activations.softmax(Nx.select(Nx.not_equal(mask, 0), scores, -1.0e9), axis: opts[:axis])

    weights * mask
  end

  defnp state_pool(entities, mask, joins, _opts) do
    live = Nx.new_axis(mask, 2)
    mean = Nx.sum(entities * live, axes: [1]) / Nx.max(1, Nx.sum(live, axes: [1]))
    source = Nx.slice_along_axis(joins, 0, 1, axis: 2) * live
    target = Nx.slice_along_axis(joins, 1, 1, axis: 2) * live

    Nx.concatenate(
      [mean, Nx.sum(entities * source, axes: [1]), Nx.sum(entities * target, axes: [1])],
      axis: 1
    )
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
