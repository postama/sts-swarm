defmodule SpireSwarm.TacticalTest do
  use ExUnit.Case, async: true

  alias Spire.{Codec, ModelObservation}
  alias SpireML.Tactical.Position
  alias SpireSwarm.{Experience, Protocol, Tactical, Tensor}

  setup_all do
    {schema, fixtures} =
      case System.get_env("SPIRE_TACTICAL_BUNDLE") do
        nil ->
          %{"schema" => schema, "parity_fixtures" => fixtures} =
            __DIR__
            |> Path.join("fixtures/tactical_v4.json.gz")
            |> File.read!()
            |> :zlib.gunzip()
            |> JSON.decode!()

          {schema, fixtures}

        dir ->
          files =
            Enum.map(
              ~w(schema parity_fixtures),
              &JSON.decode!(File.read!(Path.join(dir, &1 <> ".json")))
            )

          List.to_tuple(files)
      end

    %{metadata: schema, schema: Tensor.schema!(schema), fixtures: fixtures}
  end

  test "packs EXLA reference inputs byte for byte for each character and the mixed batch", ctx do
    frames = ctx.fixtures["frames"]
    assert Enum.map(frames, & &1["character"]) == ~w(ironclad silent defect watcher)

    prepared =
      Enum.map(frames, fn fixture ->
        combat = Codec.decode_combat(fixture["combat"])
        frame = Position.frame(combat)

        actions =
          Enum.map(frame.actions, fn reference ->
            combat |> ModelObservation.engine_action(reference) |> Codec.encode_combat_action()
          end)

        assert Enum.map(actions, &JSON.decode!/1) == Enum.map(fixture["actions"], &JSON.decode!/1)

        item = Tactical.prepare(frame)
        assert_inputs(Tensor.pack([item], ctx.schema), fixture["inputs"], ctx.metadata["inputs"])
        item
      end)

    assert_inputs(
      Tensor.pack(prepared, ctx.schema),
      ctx.fixtures["batch"]["inputs"],
      ctx.metadata["inputs"]
    )
  end

  test "calls a guide during both pure policy and PUCT combat", ctx do
    fixture = hd(ctx.fixtures["frames"])
    {combat, deck, rng} = Tactical.decode_case(fixture)

    for simulations <- [0, 4, 8] do
      guide = fn frame ->
        send(self(), :prediction)

        %{
          policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
          value: [0.5, 0.5]
        }
      end

      options = Tactical.options(ctx.metadata, simulations, 6)
      assert %{decisions: 6, truncated: true} = Tactical.run(combat, deck, rng, guide, options)
      assert_received :prediction
      flush_predictions()
    end
  end

  test "batches real search leaves without changing the seeded combats", ctx do
    cases = Enum.map(ctx.fixtures["frames"], &Tactical.decode_case/1)
    options = Tactical.options(ctx.metadata, 4, 6)

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    serial =
      Enum.map(cases, fn {combat, deck, rng} ->
        Tactical.run(combat, deck, rng, guide, options)
      end)

    batch = fn frames ->
      send(self(), {:batch, length(frames)})
      Enum.map(frames, guide)
    end

    assert Tactical.run_batch(cases, batch, options) == serial
    assert_received {:batch, 4}
  end

  test "seeded experience has deterministic public frames and verified duplicate results", ctx do
    seed = 101
    revision = String.duplicate("a", 64)
    options = Tactical.options(ctx.metadata, 4, 120)

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    {public, private} = :crypto.generate_key(:eddsa, :ed25519)

    body = %{
      "type" => "manifest",
      "protocol_version" => Protocol.version(),
      "id" => "experience",
      "workload" => "tactical_self_play",
      "start_seed" => seed,
      "chunk_size" => 1,
      "chunk_count" => 1,
      "engine_version" => "test",
      "model_revision" => revision,
      "simulations" => 4
    }

    assert {:ok, manifest} = Protocol.sign(body, "test", private)

    assert {:error, :invalid_message} =
             Protocol.sign(Map.delete(body, "simulations"), "test", private)

    assert {:ok, replica} = Protocol.new(manifest, {"test", public})

    assert {:error, :invalid_admin_signature} =
             Protocol.verify_admin(%{manifest | "simulations" => 8}, {"test", public})

    episode = Tactical.experience(seed, guide, options)
    assert [^seed, _, _, [win, hp], [_ | _]] = episode
    assert win in [0.0, 1.0] and hp >= 0 and hp <= 1
    bytes = Experience.encode(manifest, 0, [episode])
    assert Experience.encode(manifest, 0, [Tactical.experience(seed, guide, options)]) == bytes

    result = %{
      "type" => "result",
      "protocol_version" => Protocol.version(),
      "manifest_id" => "experience",
      "peer_id" => "browser-a",
      "chunk_index" => 0,
      "digest" => Experience.digest(bytes),
      "summary" => Experience.summary([episode])
    }

    assert Experience.verify!(bytes, result, manifest) == [episode]
    assert [_ | _] = Experience.examples([episode], %{})

    assert_raise ArgumentError, "experience SHA-256 mismatch", fn ->
      Experience.verify!(bytes <> " ", result, manifest)
    end

    assert {:ok, :accepted, replica} = Protocol.accept_result(replica, result)

    assert {:ok, :duplicate, replica} =
             Protocol.accept_result(replica, %{result | "peer_id" => "browser-b"})

    assert map_size(replica.results) == 1
  end

  defp flush_predictions do
    receive do
      :prediction -> flush_predictions()
    after
      0 -> :ok
    end
  end

  defp assert_inputs(packed, inputs, specs) do
    assert Enum.sort(Map.keys(packed)) == Enum.sort(Map.keys(inputs))

    for {name, values} <- inputs do
      %{shape: shape, data: data} = packed[name]
      flat = List.flatten(values)
      assert shape == dimensions(values)

      expected =
        case specs[name]["type"] do
          "int32" -> for(value <- flat, into: <<>>, do: <<value::signed-little-32>>)
          "float32" -> for(value <- flat, into: <<>>, do: <<value::float-little-32>>)
        end

      assert Base.decode64!(data) == expected, name
    end
  end

  defp dimensions([first | _] = array), do: [length(array) | dimensions(first)]
  defp dimensions(_), do: []
end
