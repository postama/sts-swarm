defmodule SpireML.Sampling do
  @moduledoc false

  def index(weights, draw), do: index(weights, draw * Enum.sum(weights), 0, nil)

  defp index([], _draw, _index, last_positive), do: last_positive
  defp index([p | _], draw, index, _) when p > 0 and draw < p, do: index

  defp index([p | rest], draw, index, _) when p > 0,
    do: index(rest, draw - p, index + 1, index)

  defp index([_ | rest], draw, index, last_positive),
    do: index(rest, draw, index + 1, last_positive)
end
