defmodule SpireSwarm.Tensor do
  @moduledoc "Flat little-endian v3 input for the browser policy/value model."

  alias SpireTactical.Features

  @magic 0x32495453
  @cache_limit 256

  def schema!(%{"version" => version, "vocabulary" => vocabulary, "scales" => scales}) do
    expected_scales =
      Map.new(Features.scales(), fn {key, scale} -> {Atom.to_string(key), scale} end)

    unless version == Features.version() and scales == expected_scales do
      raise ArgumentError, "bundle uses a different encoder schema"
    end

    %{vocabulary: vocabulary, cache_key: {__MODULE__, make_ref()}}
  end

  # Header: magic, B, E, A, M, T, NNZ. The fixed-width buffers that follow
  # are all row-major. Sparse joins store (batch-action row, slot, channel,
  # weight) as three int32s and one float32 per nonzero.
  def pack(frames, %{vocabulary: vocabulary, cache_key: cache_key}) do
    batch = length(frames)
    entities = max_count(frames, :entities)
    actions = max_count(frames, :actions)
    actors = max_count(frames, :actors)

    {owners, {_next, groups}} =
      Enum.map_reduce(frames, {1, %{}}, fn frame, groups ->
        {board, groups} = Enum.map_reduce(frame.entities, groups, &owner/2)
        {choices, groups} = Enum.map_reduce(frame.actions, groups, &owner/2)
        {{board, choices}, groups}
      end)

    cache = Process.get(cache_key, %{})

    {tags, numbers, token_owners, tokens, cache} =
      groups
      |> Enum.sort_by(&elem(&1, 1))
      |> Enum.reduce({[], [], [], 0, cache}, fn {tokens, group},
                                                {tags, numbers, ids, count, cache} ->
        {{categories, values, size}, cache} = token_group(tokens, vocabulary, cache)
        group_ids = :binary.copy(<<group::little-32>>, size)
        {[categories | tags], [values | numbers], [group_ids | ids], count + size, cache}
      end)

    Process.put(cache_key, cache)

    {joins, nnz} =
      frames
      |> Enum.with_index()
      |> Enum.reduce({[], 0}, fn {frame, batch_index}, acc ->
        frame.actions
        |> Enum.with_index(batch_index * actions)
        |> Enum.reduce(acc, fn {action, row}, acc ->
          action.joins
          |> Enum.with_index()
          |> Enum.reduce(acc, fn {channel, index}, acc ->
            Enum.reduce(Enum.sort(channel), acc, fn {slot, weight}, {entries, n} ->
              {[
                 <<row::little-32, slot::little-32, index::little-32, weight::float-little-32>>
                 | entries
               ], n + 1}
            end)
          end)
        end)
      end)

    IO.iodata_to_binary([
      <<@magic::little-32, batch::little-32, entities::little-32, actions::little-32,
        actors::little-32, tokens::little-32, nnz::little-32>>,
      Enum.reverse(tags),
      Enum.reverse(token_owners),
      Enum.map(owners, fn {board, _} -> padded_indices(board, entities) end),
      Enum.map(frames, fn frame ->
        [
          Enum.map(frame.entities, &floats(&1.fields)),
          zeroes((entities - length(frame.entities)) * 28)
        ]
      end),
      Enum.map(frames, &mask(length(&1.entities), entities)),
      Enum.map(frames, &padded_indices(&1.actors, actors)),
      Enum.map(frames, &mask(length(&1.actors), actors)),
      Enum.map(owners, fn {_, choices} -> padded_indices(choices, actions) end),
      Enum.map(frames, fn frame ->
        [
          Enum.map(frame.actions, &floats(&1.scalars)),
          zeroes((actions - length(frame.actions)) * 24)
        ]
      end),
      Enum.map(frames, fn frame ->
        [
          Enum.map(frame.actions, fn action ->
            [Enum.map(action.deltas, &floats/1), zeroes((actors - length(action.deltas)) * 22)]
          end),
          zeroes((actions - length(frame.actions)) * actors * 22)
        ]
      end),
      Enum.map(frames, fn frame ->
        [
          Enum.map(frame.actions, fn action ->
            [floats(action.affected), zeroes(actors - length(action.affected))]
          end),
          zeroes((actions - length(frame.actions)) * actors)
        ]
      end),
      Enum.map(frames, &mask(length(&1.actions), actions)),
      Enum.reverse(joins),
      Enum.reverse(numbers)
    ])
  end

  defp token_group(tokens, vocabulary, cache) do
    case cache do
      %{^tokens => encoded} ->
        {encoded, cache}

      _ ->
        tags =
          for {field, tag, scope, _} <- tokens, into: <<>> do
            <<category(vocabulary, field)::little-32, category(vocabulary, tag)::little-32,
              category(vocabulary, scope)::little-32>>
          end

        # The third feature is the ordered path length divided by 16.
        # Send the five leading floats and live path floats. JS restores zeros.
        numbers =
          tokens
          |> Enum.map(fn {_, _, _, [_, _, path | _] = values} ->
            floats(Enum.take(values, 5 + round(path * 16)))
          end)
          |> IO.iodata_to_binary()

        encoded = {tags, numbers, length(tokens)}
        cache = if map_size(cache) >= @cache_limit, do: %{}, else: cache
        {encoded, Map.put(cache, tokens, encoded)}
    end
  end

  defp owner(%{tokens: []}, state), do: {0, state}

  defp owner(%{tokens: tokens}, {next, groups} = state) do
    case groups do
      %{^tokens => group} -> {group, state}
      _ -> {next, {next + 1, Map.put(groups, tokens, next)}}
    end
  end

  defp category(vocabulary, key), do: Map.get(vocabulary, Features.category_key(key), 1)

  defp max_count(frames, name),
    do: frames |> Enum.map(&length(Map.fetch!(&1, name))) |> Enum.max()

  defp zeroes(count), do: :binary.copy(<<0, 0, 0, 0>>, count)

  defp mask(count, limit),
    do: [:binary.copy(<<1.0::float-little-32>>, count), zeroes(limit - count)]

  defp padded_indices(items, limit),
    do: [for(item <- items, into: <<>>, do: <<item::little-32>>), zeroes(limit - length(items))]

  defp floats(items), do: for(item <- items, into: <<>>, do: <<item::float-little-32>>)
end
