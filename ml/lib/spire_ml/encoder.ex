defmodule SpireML.Encoder do
  @moduledoc "Tensorizes public combat and run action candidates. References are used only while joining the frame."
  alias SpireTactical.Features

  @label_scales [20.0, 20.0, 20.0, 20.0, 1.0]

  def schema(examples) do
    examples
    |> Stream.map(&prepare(&1.observation, &1.action))
    |> schema_from_prepared()
  end

  def schema_from_prepared(prepared) do
    vocabulary = prepared |> token_categories() |> Enum.with_index(2) |> Map.new()

    %{
      version: Features.version(),
      vocabulary: vocabulary,
      scales: Features.scales(),
      label_scales: @label_scales
    }
  end

  def replay_schema(prepared, nil) do
    schema = schema_from_prepared(prepared)
    Map.put(schema, :vocabulary_capacity, max(2048, 2 * (map_size(schema.vocabulary) + 2)))
  end

  def replay_schema(prepared, %{vocabulary_capacity: capacity} = schema) do
    first = map_size(schema.vocabulary) + 2

    new_entries =
      prepared
      |> token_categories()
      |> Enum.reject(&Map.has_key?(schema.vocabulary, &1))
      |> Enum.take(capacity - first)
      |> Enum.with_index(first)

    %{schema | vocabulary: Enum.into(new_entries, schema.vocabulary)}
  end

  # Standalone checkpoints allocate one embedding row per vocabulary index.
  def replay_schema(_prepared, %{vocabulary: _} = schema), do: schema

  defp token_categories(prepared) do
    prepared
    |> Stream.flat_map(&(&1.entities ++ &1.actions))
    |> Stream.flat_map(& &1.tokens)
    |> Stream.flat_map(fn {field, tag, parent, _numbers} -> [field, tag, parent] end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defdelegate input_shapes(), to: Features
  defdelegate prepare(observation, reference), to: Features
  defdelegate prepare_tactical(observation, reference, preview), to: Features
  defdelegate prepare_tactical_frame(observation, references, previews), to: Features

  defdelegate prepare_run_frame(observation, references, previews), to: SpireTactical.RunFeatures

  def batch(prepared, schema), do: prepared |> Features.pack(schema) |> tensors()

  def tensors(arrays) do
    Map.new(arrays, fn {name, array} ->
      type = if Features.index_input?(name), do: :s32, else: :f32
      {name, Nx.tensor(array, type: type)}
    end)
  end

  def normalized_labels(labels), do: Enum.zip_with(labels, @label_scales, &(&1 / &2))
  def label_scales, do: @label_scales
end
