defmodule SpireSwarm.TacticalTest do
  use ExUnit.Case, async: true

  alias Spire.{Codec, ModelObservation}
  alias SpireML.Tactical.Position
  alias SpireSwarm.{Experience, Protocol, Tactical, TacticalWorker, Tensor}

  setup_all do
    dir = System.get_env("SPIRE_TACTICAL_BUNDLE", Path.join(__DIR__, "fixtures/tactical_exla"))

    [schema, fixtures] =
      Enum.map(
        ~w(schema parity_fixtures),
        &JSON.decode!(File.read!(Path.join(dir, &1 <> ".json")))
      )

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
    assert [^seed, hp_total, count, [win, hp] = value, [dictionary, [first | rest]]] = episode
    assert win in [0.0, 1.0] and hp >= 0 and hp <= 1
    assert length(dictionary) > 1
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

    [[[[fields, _] | entities], actors, actions], policy, selected] = first
    corrupt = [[[fields, length(dictionary)] | entities], actors, actions]
    invalid = [seed, hp_total, count, value, [dictionary, [[corrupt, policy, selected] | rest]]]
    malformed = Experience.encode(manifest, 0, [invalid])

    assert_raise ArgumentError, "invalid mechanics token group", fn ->
      Experience.verify!(
        malformed,
        %{result | "digest" => Experience.digest(malformed)},
        manifest
      )
    end

    invalid = [
      seed,
      hp_total,
      count,
      value,
      [dictionary, [[hd(first), policy, length(actions)] | rest]]
    ]

    malformed = Experience.encode(manifest, 0, [invalid])

    assert_raise ArgumentError, "invalid Tactical action index", fn ->
      Experience.verify!(
        malformed,
        %{result | "digest" => Experience.digest(malformed)},
        manifest
      )
    end

    capped = Experience.truncated(seed, hp_total, [0, 1])
    capped_bytes = Experience.encode(manifest, 0, [capped])

    capped_result = %{
      result
      | "digest" => Experience.digest(capped_bytes),
        "summary" => Experience.summary([capped])
    }

    assert Experience.verify!(capped_bytes, capped_result, manifest) == [capped]
    assert Experience.examples([capped], %{}) == []

    assert_raise ArgumentError, "experience SHA-256 mismatch", fn ->
      Experience.verify!(bytes <> " ", result, manifest)
    end

    assert {:ok, :accepted, replica} = Protocol.accept_result(replica, result)

    assert {:ok, :duplicate, replica} =
             Protocol.accept_result(replica, %{result | "peer_id" => "browser-b"})

    assert map_size(replica.results) == 1
  end

  test "the worker enables full sweeps when collecting Tactical experience", ctx do
    Task.async(fn ->
      :erlang.process_flag(:fullsweep_after, 100)

      # A zero-decision episode exercises the worker entry point without a JS bridge.
      assert [101, _hp, 0, nil, []] = TacticalWorker.experience(101, 0, [limit: 0], ctx)
      assert :erlang.process_flag(:fullsweep_after, 100) == 0
    end)
    |> Task.await()
  end

  defp flush_predictions do
    receive do
      :prediction -> flush_predictions()
    after
      0 -> :ok
    end
  end

  defp assert_inputs(packed, inputs, specs) do
    assert <<"STI2", batch::little-32, entities::little-32, actions::little-32, actors::little-32,
             tokens::little-32, nnz::little-32, body::binary>> = packed

    assert batch == length(inputs["legal_mask"])

    order = ~w(tokens token_owners entity_owners entity_fields entity_mask
               actor_entity_idx actor_mask action_owners action_scalars actor_deltas
               actor_affected legal_mask)

    for name <- order, reduce: body do
      remaining ->
        values =
          case name do
            name when name in ~w(tokens token_numbers token_owners) ->
              Enum.take(inputs[name], tokens)

            name when name in ~w(entity_owners entity_fields entity_mask) ->
              Enum.map(inputs[name], &Enum.take(&1, entities))

            name when name in ~w(actor_entity_idx actor_mask) ->
              Enum.map(inputs[name], &Enum.take(&1, actors))

            name when name in ~w(actor_deltas actor_affected) ->
              Enum.map(inputs[name], fn frame ->
                frame |> Enum.take(actions) |> Enum.map(&Enum.take(&1, actors))
              end)

            _ ->
              Enum.map(inputs[name], &Enum.take(&1, actions))
          end

        flat = List.flatten(values)

        expected =
          case specs[name]["type"] do
            "int32" -> for value <- flat, into: <<>>, do: <<value::signed-little-32>>
            "float32" -> for value <- flat, into: <<>>, do: <<value::float-little-32>>
          end

        size = byte_size(expected)
        assert <<^expected::binary-size(^size), tail::binary>> = remaining, name
        tail
    end
    |> then(fn remaining ->
      expected =
        for {frame, b} <- Enum.with_index(inputs["action_joins"]),
            {row, a} <- Enum.with_index(Enum.take(frame, actions)),
            channel <- 0..2,
            {values, e} <- Enum.with_index(Enum.take(row, entities)),
            weight = Enum.at(values, channel),
            weight > 0.0,
            into: <<>>,
            do:
              <<b * actions + a::little-32, e::little-32, channel::little-32,
                weight::float-little-32>>

      assert byte_size(expected) == nnz * 16

      tail =
        for [_, _, path | _] = row <- Enum.take(inputs["token_numbers"], tokens),
            value <- Enum.take(row, 5 + round(path * 16)),
            into: <<>>,
            do: <<value::float-little-32>>

      assert remaining == expected <> tail
    end)
  end
end
