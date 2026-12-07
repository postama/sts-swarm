defmodule SpireSwarm.Experience do
  @moduledoc """
  Compact frame encoding for campaign experience. Frames carry the structured public
  feature projection, in legal-action order, with frame-local entity sharing.
  """

  alias SpireTactical.Features

  @dictionary_key {__MODULE__, :token_groups}

  # Campaign continuations carry this table with their private checkpoints.
  # A decision only retains compact references after it leaves the collector.
  def with_dictionary(dictionary, work) do
    previous =
      Process.put(@dictionary_key, if(dictionary, do: {dictionary, []}, else: {%{[] => 0}, [[]]}))

    try do
      result = work.()
      {dictionary, added} = Process.get(@dictionary_key)
      {result, dictionary, Enum.map(Enum.reverse(added), &encode_tokens/1)}
    after
      if previous,
        do: Process.put(@dictionary_key, previous),
        else: Process.delete(@dictionary_key)
    end
  end

  def encode_frame(prepared), do: encode_frame(prepared, &encode_tokens/1)
  def encode_shared_frame(prepared), do: encode_frame(prepared, &token_group/1)

  defp token_group(tokens) do
    {groups, added} = Process.get(@dictionary_key)

    case groups do
      %{^tokens => group} ->
        group

      _ ->
        next = map_size(groups)
        Process.put(@dictionary_key, {Map.put(groups, tokens, next), [tokens | added]})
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
end
