defmodule SpireSwarm.Experience do
  @moduledoc """
  Wire format for Tactical experience. Frames carry the structured public
  feature projection, in legal-action order, with frame-local entity sharing.
  """

  alias SpireTactical.Features

  @dictionary_key {__MODULE__, :token_groups}

  def episode(seed, outcome, decisions) do
    value = [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]

    {frames, dictionary} =
      with_dictionary(nil, fn ->
        Enum.map(decisions, fn {prepared, policy, selected} ->
          [encode_shared_frame(prepared), policy, selected]
        end)
      end)

    [seed, outcome.hp, length(frames), value, [dictionary_entries(dictionary), frames]]
  end

  def truncated(seed, hp, selected), do: [seed, hp, length(selected), nil, selected]

  # Campaign continuations carry this table with their private checkpoints.
  # A decision only retains compact references after it leaves the collector.
  def with_dictionary(dictionary, work) do
    previous = Process.put(@dictionary_key, dictionary || %{[] => 0})

    try do
      {work.(), Process.get(@dictionary_key)}
    after
      if previous,
        do: Process.put(@dictionary_key, previous),
        else: Process.delete(@dictionary_key)
    end
  end

  def dictionary_entries(dictionary) do
    dictionary
    |> Enum.sort_by(&elem(&1, 1))
    |> Enum.map(fn {tokens, _} -> encode_tokens(tokens) end)
  end

  def encode_frame(prepared), do: encode_frame(prepared, &encode_tokens/1)
  def encode_shared_frame(prepared), do: encode_frame(prepared, &token_group/1)

  defp token_group(tokens) do
    groups = Process.get(@dictionary_key)

    case groups do
      %{^tokens => group} ->
        group

      _ ->
        next = map_size(groups)
        Process.put(@dictionary_key, Map.put(groups, tokens, next))
        next
    end
  end

  defp encode_frame(%{entities: entities, actors: actors, actions: actions}, encode) do
    board = Enum.map(entities, &[&1.fields, encode.(&1.tokens)])

    candidates =
      Enum.map(actions, fn candidate ->
        joins =
          for {channel, index} <- Enum.with_index(candidate.joins),
              {slot, weight} <- Enum.sort(channel),
              do: [slot, index, weight]

        [
          candidate.scalars,
          encode.(candidate.tokens),
          joins,
          candidate.deltas,
          candidate.affected
        ]
      end)

    [board, actors, candidates]
  end

  defp encode_tokens(tokens) do
    Enum.map(tokens, fn {field, tag, scope, numbers} ->
      [
        Features.category_key(field),
        Features.category_key(tag),
        Features.category_key(scope),
        numbers
      ]
    end)
  end

  def digest(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  def encode(manifest, index, episodes) do
    JSON.encode!([3, manifest["id"], manifest["model_revision"], index, episodes])
  end

  def verify!(bytes, result, manifest) do
    unless digest(bytes) == result["digest"],
      do: raise(ArgumentError, "experience SHA-256 mismatch")

    %{"id" => id, "model_revision" => revision, "start_seed" => start, "chunk_size" => size} =
      manifest

    %{"manifest_id" => ^id, "chunk_index" => index, "summary" => reported} = result

    case JSON.decode(bytes) do
      {:ok, [3, ^id, ^revision, ^index, episodes]}
      when is_list(episodes) and length(episodes) == size ->
        seeds = Enum.to_list((start + index * size)..(start + (index + 1) * size - 1))

        if Enum.map(episodes, &hd/1) != seeds or summary(episodes) != reported,
          do: raise(ArgumentError, "experience seeds or summary mismatch")

        for [_, _, _, [_win, _hp], [groups, frames]] <- episodes do
          dictionary = List.to_tuple(groups)
          Enum.each(frames, &decode_decision(&1, %{}, dictionary))
        end

        episodes

      _ ->
        raise ArgumentError, "experience does not match its manifest and chunk index"
    end
  end

  def summary(episodes) do
    Enum.reduce(
      episodes,
      %{
        "count" => length(episodes),
        "wins" => 0,
        "losses" => 0,
        "truncated" => 0,
        "hp" => 0,
        "decisions" => 0,
        "act_ii" => 0,
        "act_iii" => 0
      },
      fn
        [_seed, hp, decisions, value, frames], totals
        when is_integer(hp) and hp >= 0 and is_integer(decisions) and decisions in 0..120 ->
          status = status!(value, frames, decisions)

          totals
          |> Map.update!(status, &(&1 + 1))
          |> Map.update!("hp", &(&1 + hp))
          |> Map.update!("decisions", &(&1 + decisions))

        _, _ ->
          raise ArgumentError, "invalid Tactical episode"
      end
    )
  end

  defp status!(nil, selected, decisions)
       when is_list(selected) and length(selected) == decisions do
    unless Enum.all?(selected, &(is_integer(&1) and &1 >= 0)),
      do: raise(ArgumentError, "invalid truncated Tactical action index")

    "truncated"
  end

  defp status!([win, hp], [groups, frames], decisions)
       when win in [0.0, 1.0, 0, 1] and is_number(hp) and hp >= 0 and hp <= 1 and
              is_list(groups) and is_list(frames) and length(frames) == decisions and
              decisions > 0,
       do: if(win == 1, do: "wins", else: "losses")

  defp status!(_, _, _), do: raise(ArgumentError, "invalid Tactical terminal outcome")

  def examples(episodes, vocabulary) do
    categories =
      Map.new(vocabulary, fn {category, _index} -> {Features.category_key(category), category} end)

    Enum.flat_map(episodes, fn
      [_, _, _, nil, _] ->
        []

      [_seed, _hp, _decisions, value, [groups, frames]] ->
        dictionary = List.to_tuple(groups)

        Enum.map(frames, fn row ->
          {prepared, policy} = decode_decision(row, categories, dictionary)
          %{prepared: prepared, policy: policy, value: value}
        end)
    end)
  end

  defp decode_decision([frame, policy, selected], categories, dictionary) do
    prepared = decode_frame(frame, categories, dictionary)
    action_count = length(prepared.actions)

    unless is_integer(selected) and selected >= 0 and selected < action_count,
      do: raise(ArgumentError, "invalid Tactical action index")

    unless is_list(policy) and length(policy) == action_count and
             Enum.all?(policy, &(is_number(&1) and &1 >= 0 and &1 <= 1)) and
             abs(Enum.sum(policy) - 1) < 1.0e-6,
           do: raise(ArgumentError, "invalid Tactical visit policy")

    {prepared, policy}
  end

  defp decode_decision(_, _, _), do: raise(ArgumentError, "invalid Tactical decision")

  def decode_frame(frame, categories, dictionary \\ nil)

  def decode_frame([[_ | _] = board, [_ | _] = actors, [_ | _] = actions], categories, dictionary) do
    shapes = Features.input_shapes()
    {_, _, field_width} = shapes["entity_fields"]
    {_, _, scalar_width} = shapes["action_scalars"]
    {_, _, _, delta_width} = shapes["actor_deltas"]
    {_, token_width} = shapes["token_numbers"]
    size = length(board)
    actor_count = length(actors)

    unless actor_count <= 8 and Enum.uniq(actors) == actors and
             Enum.all?(actors, &(is_integer(&1) and &1 > 0 and &1 < size)),
           do: raise(ArgumentError, "invalid actor entity slots")

    decode_tokens = fn tokens ->
      Enum.map(resolve_tokens(tokens, dictionary), fn
        [field, tag, scope, numbers] ->
          {category!(field, categories), category!(tag, categories), category!(scope, categories),
           numbers!(numbers, token_width)}

        _ ->
          raise ArgumentError, "invalid mechanics token"
      end)
    end

    entities =
      Enum.map(board, fn
        [fields, tokens] ->
          %{fields: numbers!(fields, field_width), tokens: decode_tokens.(tokens)}

        _ ->
          raise ArgumentError, "invalid board entity"
      end)

    candidates =
      Enum.map(actions, fn
        [scalars, tokens, joins, deltas, affected]
        when is_list(joins) and is_list(deltas) and length(deltas) == actor_count ->
          affected = numbers!(affected, actor_count)

          unless Enum.all?(affected, &(&1 == 0 or &1 == 1)),
            do: raise(ArgumentError, "invalid actor affected mask")

          %{
            scalars: numbers!(scalars, scalar_width),
            tokens: decode_tokens.(tokens),
            joins: decode_joins(joins, size),
            deltas: Enum.map(deltas, &numbers!(&1, delta_width)),
            affected: affected
          }

        _ ->
          raise ArgumentError, "invalid action features"
      end)

    %{entities: entities, actors: actors, actions: candidates}
  end

  def decode_frame(_, _, _), do: raise(ArgumentError, "invalid board-once frame")

  defp resolve_tokens(tokens, nil) when is_list(tokens), do: tokens

  defp resolve_tokens(index, groups)
       when is_tuple(groups) and is_integer(index) and index >= 0 and index < tuple_size(groups) do
    case elem(groups, index) do
      tokens when is_list(tokens) -> tokens
      _ -> raise ArgumentError, "invalid mechanics token group"
    end
  end

  defp resolve_tokens(_, _), do: raise(ArgumentError, "invalid mechanics token group")

  defp decode_joins(joins, size) do
    channels =
      Enum.reduce(joins, {%{}, %{}, %{}}, fn
        [slot, channel, weight], acc
        when is_integer(slot) and slot >= 0 and slot < size and channel in 0..2 and
               is_number(weight) and weight > 0 and weight <= 1 ->
          values = elem(acc, channel)

          if Map.has_key?(values, slot), do: raise(ArgumentError, "duplicate action join")
          put_elem(acc, channel, Map.put(values, slot, weight))

        _, _ ->
          raise ArgumentError, "invalid action join"
      end)

    channels = Tuple.to_list(channels)

    unless Enum.all?(
             channels,
             &(map_size(&1) == 0 or abs(Enum.sum(Map.values(&1)) - 1) < 1.0e-6)
           ),
           do: raise(ArgumentError, "invalid action join weights")

    channels
  end

  defp category!(key, categories) when is_binary(key), do: Map.get(categories, key, key)
  defp category!(_, _), do: raise(ArgumentError, "invalid Tactical category")

  defp numbers!(numbers, width) when is_list(numbers) and length(numbers) == width do
    unless Enum.all?(numbers, &(is_number(&1) and abs(&1) <= 1.0e6)),
      do: raise(ArgumentError, "invalid Tactical feature value")

    numbers
  end

  defp numbers!(_, _), do: raise(ArgumentError, "invalid Tactical feature width")
end
