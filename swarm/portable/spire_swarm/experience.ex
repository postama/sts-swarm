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
end
