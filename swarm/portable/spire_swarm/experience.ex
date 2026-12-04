defmodule SpireSwarm.Experience do
  @moduledoc """
  Wire format for Tactical experience. Frames carry the structured public
  feature projection, in legal-action order, with frame-local entity sharing.
  """

  alias SpireTactical.Features

  def episode(seed, outcome, frames) do
    value = [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
    [seed, outcome.hp, length(frames), value, frames]
  end

  def truncated(seed, decisions), do: [seed, 0, decisions, nil, []]

  def encode_frame(prepared) do
    {candidates, {_indices, entities}} =
      Enum.map_reduce(prepared, {%{}, []}, fn candidate, state ->
        {owners, state} =
          Enum.map_reduce(candidate.entities, state, fn entity, {indices, entities} = state ->
            case indices do
              %{^entity => index} ->
                {index, state}

              _ ->
                index = map_size(indices)
                {index, {Map.put(indices, entity, index), [encode_entity(entity) | entities]}}
            end
          end)

        {[candidate.action, owners], state}
      end)

    [candidates, Enum.reverse(entities)]
  end

  defp encode_entity(entity) do
    tokens =
      Enum.map(entity.tokens, fn {field, tag, scope, numbers} ->
        [
          Features.category_key(field),
          Features.category_key(tag),
          Features.category_key(scope),
          numbers
        ]
      end)

    [entity.fields, entity.joins, tokens]
  end

  def digest(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  def encode(manifest, index, episodes) do
    JSON.encode!([1, manifest["id"], manifest["model_revision"], index, episodes])
  end

  def verify!(bytes, result, manifest) do
    unless digest(bytes) == result["digest"],
      do: raise(ArgumentError, "experience SHA-256 mismatch")

    %{"id" => id, "model_revision" => revision, "start_seed" => start, "chunk_size" => size} =
      manifest

    %{"manifest_id" => ^id, "chunk_index" => index, "summary" => reported} = result

    case JSON.decode(bytes) do
      {:ok, [1, ^id, ^revision, ^index, episodes]}
      when is_list(episodes) and length(episodes) == size ->
        seeds = Enum.to_list((start + index * size)..(start + (index + 1) * size - 1))

        if Enum.map(episodes, &hd/1) != seeds or summary(episodes) != reported,
          do: raise(ArgumentError, "experience seeds or summary mismatch")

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

  defp status!(nil, [], _decisions), do: "truncated"

  defp status!([win, hp], frames, decisions)
       when win in [0.0, 1.0, 0, 1] and is_number(hp) and hp >= 0 and hp <= 1 and
              is_list(frames) and length(frames) == decisions and decisions > 0,
       do: if(win == 1, do: "wins", else: "losses")

  defp status!(_, _, _), do: raise(ArgumentError, "invalid Tactical terminal outcome")

  def examples(episodes, vocabulary) do
    categories =
      Map.new(vocabulary, fn {category, _index} -> {Features.category_key(category), category} end)

    for [_seed, _hp, _decisions, value, frames] <- episodes,
        [frame, policy] <- frames do
      prepared = decode_frame(frame, categories)

      unless is_list(policy) and length(policy) == length(prepared) and
               Enum.all?(policy, &(is_number(&1) and &1 >= 0 and &1 <= 1)) and
               abs(Enum.sum(policy) - 1) < 1.0e-6,
             do: raise(ArgumentError, "invalid Tactical visit policy")

      %{prepared: prepared, policy: policy, value: value}
    end
  end

  defp decode_frame([[_ | _] = candidates, entities], categories) when is_list(entities) do
    shapes = Features.input_shapes()
    {_, _, field_width} = shapes["entity_fields"]
    {_, token_width} = shapes["token_numbers"]

    table =
      entities
      |> Enum.map(fn [fields, joins, tokens] ->
        %{
          fields: numbers!(fields, field_width),
          joins: numbers!(joins, 2),
          tokens:
            Enum.map(tokens, fn [field, tag, scope, numbers] ->
              {category!(field, categories), category!(tag, categories),
               category!(scope, categories), numbers!(numbers, token_width)}
            end)
        }
      end)
      |> List.to_tuple()

    Enum.map(candidates, fn [action, owners] ->
      unless is_list(owners) and
               Enum.all?(owners, &(is_integer(&1) and &1 >= 0 and &1 < tuple_size(table))),
             do: raise(ArgumentError, "invalid Tactical entity references")

      %{action: numbers!(action, 3), entities: Enum.map(owners, &elem(table, &1))}
    end)
  end

  defp decode_frame(_, _), do: raise(ArgumentError, "invalid Tactical frame")

  defp category!(key, categories) when is_binary(key), do: Map.get(categories, key, key)
  defp category!(_, _), do: raise(ArgumentError, "invalid Tactical category")

  defp numbers!(numbers, width) when is_list(numbers) and length(numbers) == width do
    unless Enum.all?(numbers, &(is_number(&1) and abs(&1) <= 1.0e6)),
      do: raise(ArgumentError, "invalid Tactical feature value")

    numbers
  end

  defp numbers!(_, _), do: raise(ArgumentError, "invalid Tactical feature width")
end
