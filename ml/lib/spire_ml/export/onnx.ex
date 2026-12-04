defmodule SpireML.Export.ONNX do
  @moduledoc false
  import Bitwise

  @opset 18
  @types %{"float32" => 1, "int32" => 6, "int64" => 7}
  def opset, do: @opset

  def encode(nodes, constants, inputs, outputs) do
    graph = [
      Enum.map(nodes, &field(1, encode_node(&1))),
      field(2, "spire_tactical"),
      Enum.map(constants, &field(5, tensor(&1))),
      Enum.map(Enum.sort(inputs), &field(11, value_info(&1))),
      Enum.map(Enum.sort(outputs), &field(12, value_info(&1)))
    ]

    IO.iodata_to_binary([
      field(1, 8),
      field(2, "SpireML"),
      field(7, graph),
      field(8, field(2, @opset))
    ])
  end

  defp encode_node({op, output, inputs, attrs}) do
    [
      Enum.map(inputs, &field(1, &1)),
      field(2, output),
      field(3, output),
      field(4, op),
      Enum.map(attrs, &field(5, attribute(&1)))
    ]
  end

  defp attribute({key, value}) do
    [field(1, Atom.to_string(key)) | attribute_value(value)]
  end

  defp attribute_value(value) when is_integer(value), do: [field(3, value), field(20, 2)]
  defp attribute_value(value) when is_binary(value), do: [field(4, value), field(20, 3)]

  defp attribute_value(values) when is_list(values),
    do: [Enum.map(values, &field(8, &1)), field(20, 7)]

  defp tensor({name, type, shape, binary}) do
    [
      Enum.map(shape, &field(1, &1)),
      field(2, Map.fetch!(@types, type)),
      field(8, name),
      field(9, binary)
    ]
  end

  defp value_info({name, %{type: type, shape: dimensions}}) do
    shape = Enum.map(dimensions, &field(1, dimension(&1)))
    [field(1, name), field(2, field(1, [field(1, Map.fetch!(@types, type)), field(2, shape)]))]
  end

  defp dimension(n) when is_integer(n), do: field(1, n)
  defp dimension(symbol), do: field(2, symbol)

  # Only the protobuf wire types used by the graph above are needed.
  defp field(tag, value) when is_integer(value), do: [varint(tag <<< 3), varint(value)]

  defp field(tag, bytes),
    do: [varint(tag <<< 3 ||| 2), varint(IO.iodata_length(bytes)), bytes]

  defp varint(n) when n < 0, do: varint(n + (1 <<< 64))
  defp varint(n) when n < 128, do: n
  defp varint(n), do: [128 ||| (n &&& 127) | List.wrap(varint(n >>> 7))]
end
