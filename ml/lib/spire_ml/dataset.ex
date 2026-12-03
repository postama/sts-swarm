defmodule SpireML.Dataset do
  @moduledoc "Seed-addressed dataset shards and their immutable index."
  alias SpireML.{Artifact, Rollout, Scenario}

  def rows(spec, split, range) do
    %{"recipe" => recipe, "seeds" => [first, last]} = Map.fetch!(spec["splits"], split)

    recipe = Scenario.prepare(recipe)

    Enum.map(range, fn seed ->
      unless seed in first..last, do: raise(ArgumentError, "seed outside declared split")
      {examples, counts} = Rollout.samples(recipe, seed, spec["decisions"])
      %{seed: seed, examples: examples, counts: counts}
    end)
  end

  def generate(spec, root, provenance) do
    spec_id = Artifact.write(root, :dataset_spec, %{spec: spec, provenance: provenance})

    splits =
      Map.new(spec["splits"], fn {name, %{"seeds" => [first, last]}} ->
        shards =
          first..last
          |> Stream.chunk_every(spec["shard_size"])
          |> Enum.map(fn chunk ->
            seeds = [hd(chunk), List.last(chunk)]
            rows = rows(spec, name, chunk)
            Artifact.write(root, :shard, %{spec: spec_id, split: name, seeds: seeds, rows: rows})
          end)

        {name, shards}
      end)

    Artifact.write(root, :dataset, %{spec: spec_id, splits: splits})
  end

  def read_split(root, dataset, split) do
    Enum.flat_map(Map.fetch!(dataset.splits, split), fn hash ->
      %{spec: spec, split: ^split, rows: rows} = Artifact.read(root, :shard, hash)
      true = spec == dataset.spec
      rows
    end)
  end

  def examples(rows), do: Enum.flat_map(rows, & &1.examples)
end
