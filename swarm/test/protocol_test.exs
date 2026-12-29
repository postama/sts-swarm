defmodule SpireSwarm.ProtocolTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Protocol

  @room "experiments"
  @revision String.duplicate("a", 64)

  defp generate_keypair do
    {pub, priv} = :crypto.generate_key(:eddsa, :ed25519)
    pub_hex = Base.encode16(pub, case: :lower)
    {:ok, authority} = Protocol.pin_authority(@room, pub_hex)
    {authority, priv}
  end

  defp train_body(overrides \\ %{}) do
    Map.merge(
      %{
        "id" => "series:2",
        "series_id" => "series",
        "round" => 2,
        "rounds" => 3,
        "phase" => "train",
        "workload" => "campaign_self_play",
        "start_seed" => 105,
        "chunk_size" => 1,
        "chunk_count" => 5,
        "engine_version" => "test",
        "model_revision" => @revision,
        "simulations" => 1,
        "ascension" => 13,
        "width" => 32,
        "heads" => 4,
        "layers" => 2,
        "learning_rate" => 0.001,
        "eval_runs" => 0,
        "character" => "all",
        "strategic_replay_rounds" => 1,
        "tactical_replay_rounds" => 3,
        "label" => "Wide model"
      },
      overrides
    )
  end

  test "prepares canonical admin payloads and exposes protocol constants" do
    assert Protocol.constants()["campaign_characters"] == Protocol.campaign_characters()
    assert Protocol.constants()["protocol_version"] == 3
    assert Protocol.constants()["blob_part_bytes"] == 12 * 1024
    assert Protocol.constants()["max_blob_parts"] == 2048
    assert Protocol.constants()["gradient_batch_ms"] == Protocol.gradient_batch_ms()

    {:ok, %{message: message, payload: payload}} =
      Protocol.prepare_admin("manifest", train_body(), @room, 123)

    assert message["created_at"] == 123
    assert payload == Protocol.canonical_payload(message)
    assert {:error, :invalid_admin_message} = Protocol.prepare_admin("hello", %{}, @room, 123)
  end

  test "blob frames are not OTP wire messages" do
    digest = String.duplicate("a", 64)

    for {type, body} <- [
          {"blob_request", %{"digest" => digest}},
          {"blob_part", %{"digest" => digest, "index" => 0, "parts" => 1, "data" => "YQ=="}}
        ] do
      frame = Map.merge(body, %{"type" => type, "protocol_version" => 3})
      assert {:error, :invalid_message} = Protocol.validate(frame)
      assert {:error, :invalid_message} = Protocol.wire_message(type, body)
      assert {:error, :version_mismatch} = Protocol.validate(%{frame | "protocol_version" => 2})
    end
  end

  test "learned manifests validate signed settings and the entire training seed span" do
    {authority, priv} = generate_keypair()

    {:ok, manifest} =
      Protocol.sign_admin(
        "manifest",
        train_body(%{"eval_runs" => 8, "eval_start_seed" => 115}),
        @room,
        priv
      )

    assert manifest["created_at"] > 0
    assert :ok = Protocol.verify_admin(manifest, authority)
    assert {:ok, %{"eval_runs" => 8}} = Protocol.validate(%{manifest | "eval_start_seed" => 92})

    without_seed = Map.delete(manifest, "eval_start_seed")
    assert {:error, :invalid_message} = Protocol.validate(without_seed)
    assert {:ok, %{"eval_runs" => 0}} = Protocol.validate(%{without_seed | "eval_runs" => 0})

    invalid_changes = [
      %{"eval_start_seed" => 93},
      %{"eval_start_seed" => 100},
      %{"eval_start_seed" => 114},
      %{"chunk_size" => 2},
      %{"eval_start_seed" => 9_007_199_254_740_991},
      %{"eval_runs" => 257},
      %{"start_seed" => 0},
      %{"width" => 31},
      %{"heads" => 3},
      %{"layers" => 5},
      %{"ascension" => 14},
      %{"label" => " untrimmed"},
      %{"created_at" => 0},
      %{"phase" => "eval"},
      %{"workload" => "combat"},
      %{"workload" => "run"}
    ]

    for change <- invalid_changes do
      mutated = Map.merge(manifest, change)
      assert {:error, :invalid_message} = Protocol.validate(mutated)
      refute Protocol.same_manifest?(manifest, mutated)
    end
  end

  test "signed series can reach round 200 and rejects 201" do
    {authority, priv} = generate_keypair()

    {:ok, manifest} =
      Protocol.sign_admin(
        "manifest",
        train_body(%{
          "id" => "series:200",
          "round" => 200,
          "rounds" => 200,
          "start_seed" => 1095
        }),
        @room,
        priv
      )

    assert :ok = Protocol.verify_admin(manifest, authority)
    assert {:error, :invalid_message} = Protocol.validate(%{manifest | "rounds" => 201})
  end

  test "detects protocol version mismatch and tampered admin signatures" do
    {authority, priv} = generate_keypair()
    {:ok, manifest} = Protocol.sign_admin("manifest", train_body(), @room, priv)

    assert {:error, :version_mismatch} =
             Protocol.validate(%{manifest | "protocol_version" => 2})

    tampered = %{manifest | "label" => "Tampered"}
    assert {:error, :invalid_admin_signature} = Protocol.verify_admin(tampered, authority)

    {:ok, other_room_auth} = Protocol.pin_authority("other", authority.public_hex)
    assert {:error, :invalid_admin_signature} = Protocol.verify_admin(manifest, other_room_auth)
  end

  test "canonical JSON matches JS formatting for floats and sorted keys" do
    payload =
      Protocol.canonical_payload(%{
        "z" => 1.0,
        "a" => 1.0e-5,
        "m" => 0.001,
        "b" => [1.0, 0.9],
        "signature" => String.duplicate("f", 128)
      })

    assert payload == ~s({"a":0.00001,"b":[1,0.9],"m":0.001,"z":1})
  end

  test "validates claim TTLs and single-campaign result summaries" do
    {:ok, claim} =
      Protocol.wire_message("claim", %{
        "manifest_id" => "series:2",
        "chunk_index" => 0,
        "peer_id" => "worker",
        "ttl_ms" => Protocol.max_lease_ms()
      })

    for bad_ttl <- [0, Protocol.max_lease_ms() + 1, 1.5] do
      assert {:error, :invalid_message} = Protocol.validate(%{claim | "ttl_ms" => bad_ttl})
    end

    summary = %{
      "count" => 1,
      "wins" => 0,
      "losses" => 1,
      "truncated" => 0,
      "hp" => 0,
      "decisions" => 25,
      "act_ii" => 0,
      "act_iii" => 0,
      "total_floors" => 3,
      "combats" => 2,
      "combat_wins" => 1,
      "combat_hp" => 5,
      "combat_deck_size" => 20,
      "card_claims" => 1,
      "card_skips" => 0
    }

    {:ok, result} =
      Protocol.wire_message("result", %{
        "manifest_id" => "series:2",
        "chunk_index" => 0,
        "peer_id" => "worker",
        "digest" => @revision,
        "summary" => summary
      })

    for bad <- [
          Map.delete(summary, "total_floors"),
          %{summary | "count" => 2},
          %{summary | "truncated" => 1},
          %{summary | "act_iii" => 1},
          %{summary | "combat_wins" => 3}
        ] do
      assert {:error, :invalid_message} = Protocol.validate(%{result | "summary" => bad})
    end
  end

  test "encodes and checks completed chunk bitsets matching protocol.mjs" do
    hex = Protocol.encode_completed_bitset(10, [0, 3, 9])
    assert hex == "0902"
    assert Protocol.chunk_completed?(hex, 0)
    refute Protocol.chunk_completed?(hex, 1)
    assert Protocol.chunk_completed?(hex, 3)
    assert Protocol.chunk_completed?(hex, 9)
    refute Protocol.chunk_completed?(hex, 10)
    refute Protocol.chunk_completed?(nil, 0)
  end

  test "validates launch provenance fields for fresh, resumed, and historical manifests" do
    {authority, priv} = generate_keypair()
    round1 = train_body(%{"id" => "series:1", "round" => 1, "start_seed" => 100})
    parent = String.duplicate("b", 64)

    {:ok, fresh} =
      Protocol.sign_admin(
        "manifest",
        Map.merge(round1, %{
          "launch_mode" => "fresh",
          "optimizer_state" => "fresh",
          "init_seed" => 777
        }),
        @room,
        priv
      )

    assert :ok = Protocol.verify_admin(fresh, authority)

    {:ok, resumed} =
      Protocol.sign_admin(
        "manifest",
        Map.merge(round1, %{
          "model_revision" => parent,
          "launch_mode" => "resume",
          "optimizer_state" => "restored",
          "parent_model_revision" => parent
        }),
        @room,
        priv
      )

    assert :ok = Protocol.verify_admin(resumed, authority)

    {:ok, resumed_round2} =
      Protocol.sign_admin(
        "manifest",
        train_body(%{
          "launch_mode" => "resume",
          "optimizer_state" => "restored",
          "parent_model_revision" => parent
        }),
        @room,
        priv
      )

    assert :ok = Protocol.verify_admin(resumed_round2, authority)

    {:ok, historical} = Protocol.sign_admin("manifest", round1, @room, priv)
    assert :ok = Protocol.verify_admin(historical, authority)

    invalid_manifests = [
      Map.put(fresh, "optimizer_state", "restored"),
      Map.put(fresh, "init_seed", -1),
      Map.put(fresh, "parent_model_revision", parent),
      Map.put(resumed, "optimizer_state", "fresh"),
      Map.put(resumed, "init_seed", 1),
      Map.put(resumed, "parent_model_revision", "not-hex"),
      Map.put(resumed, "model_revision", @revision),
      Map.put(historical, "launch_mode", "fresh"),
      Map.put(historical, "init_seed", 101),
      Map.put(historical, "parent_model_revision", parent),
      Map.put(historical, "optimizer_state", "fresh")
    ]

    for invalid <- invalid_manifests do
      assert {:error, :invalid_message} = Protocol.validate(invalid)
    end

    refute Protocol.same_manifest?(fresh, Map.put(fresh, "init_seed", 778))
    refute Protocol.same_manifest?(resumed, Map.put(resumed, "parent_model_revision", @revision))
  end

  test "validates final panel evaluation manifests and rejects misuse" do
    {authority, priv} = generate_keypair()

    base =
      train_body(%{
        "round" => 1,
        "rounds" => 1,
        "phase" => "eval",
        "eval_panel" => "final",
        "eval_runs" => 4,
        "eval_start_seed" => 2_000_000,
        "start_seed" => 2_000_000,
        "chunk_count" => 4
      })

    {:ok, baseline} =
      Protocol.sign_admin(
        "manifest",
        Map.merge(base, %{
          "id" => Protocol.final_eval_id("series", "baseline"),
          "eval_role" => "baseline",
          "model_revision" => String.duplicate("1", 64)
        }),
        @room,
        priv
      )

    {:ok, candidate} =
      Protocol.sign_admin(
        "manifest",
        Map.merge(base, %{
          "id" => Protocol.final_eval_id("series", "candidate"),
          "eval_role" => "candidate",
          "model_revision" => String.duplicate("2", 64)
        }),
        @room,
        priv
      )

    assert :ok = Protocol.verify_admin(baseline, authority)
    assert :ok = Protocol.verify_admin(candidate, authority)
    refute Protocol.same_manifest?(baseline, candidate)

    for invalid <- [
          Map.delete(baseline, "eval_role"),
          Map.delete(baseline, "eval_panel"),
          Map.put(baseline, "eval_panel", "development"),
          Map.put(baseline, "eval_role", "other"),
          Map.put(baseline, "id", Protocol.eval_id("series", 1)),
          Map.put(baseline, "id", Protocol.final_eval_id("series", "candidate")),
          Map.merge(train_body(), %{"eval_panel" => "final", "eval_role" => "baseline"})
        ] do
      assert {:error, :invalid_message} = Protocol.validate(invalid)
    end
  end
end
