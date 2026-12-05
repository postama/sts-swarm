defmodule SpireSwarm.Tensor do
  @moduledoc "Tactical tensors packed as row-major little-endian IEEE float32 or signed int32."

  alias SpireTactical.Features

  def schema!(%{"version" => version, "vocabulary" => vocabulary, "scales" => scales}) do
    expected_scales =
      Map.new(Features.scales(), fn {key, scale} -> {Atom.to_string(key), scale} end)

    unless version == Features.version() and scales == expected_scales do
      raise ArgumentError, "Tactical bundle uses a different encoder schema"
    end

    %{version: version, vocabulary: vocabulary, serialized_vocabulary: true}
  end

  def pack(prepared, schema) do
    prepared
    |> Features.policy_arrays(schema)
    |> Map.new(fn {name, array} ->
      dimensions = shape(array)
      type = if Features.index_input?(name), do: :int, else: :float
      binary = array |> encode(length(dimensions), type) |> IO.iodata_to_binary()
      {name, %{shape: dimensions, data: Base.encode64(binary)}}
    end)
  end

  defp encode(array, 1, :int),
    do: for(value <- array, into: <<>>, do: <<value::signed-little-32>>)

  defp encode(array, 1, :float),
    do: for(value <- array, into: <<>>, do: <<value::float-little-32>>)

  defp encode(array, depth, type), do: Enum.map(array, &encode(&1, depth - 1, type))

  defp shape([first | _] = array), do: [length(array) | shape(first)]
  defp shape(_), do: []
end
