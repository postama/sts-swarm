defmodule Spire.ScryTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    Scry,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/scry.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)

  defp state(zones, seed \\ 42),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 40, 40)},
        seed
      )
      |> State.put_zones("p", zones)

  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
  defp catalog(copies), do: Catalog.new([idle()], Map.new(copies, &{&1, "idle"}))

  defp snapshot(state, expected) do
    zones = State.zones!(state, "p")
    assert zones.draw == expected["draw"]
    assert zones.discard == expected["discard"]
    assert zones.hand == expected["hand"]

    assert if(state.pending_choice, do: state.pending_choice.candidates, else: []) ==
             expected["revealed"]

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "48 Python cases compare bounded reveal and every discard subset without drawing or reshuffling" do
    for example <- @fixtures["cases"] do
      initial =
        state(
          Zones.new(
            hand: ["held"],
            draw: example["draw"],
            discard: ["old"],
            draw_blocked: example["blocked"]
          ),
          example["seed"]
        )

      catalog = catalog(example["draw"] ++ ["held", "old"])
      rule = Scry.new("p", count(example["count"]))
      {waiting, _} = Program.run(initial, rule, catalog: catalog)
      snapshot(waiting, example["waiting"])
      assert TurnStats.get(waiting, "p").cards_drawn == 0
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
      assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        preview = Choices.preview(waiting, result["selected"])
        {done, trace} = Choices.resolve(waiting, result["selected"])
        snapshot(done, result["after"])
        assert preview == %{observation: State.observe(done), trace: trace}
        revealed = example["waiting"]["revealed"] -- result["selected"]
        assert State.zones!(done, "p").known_top == revealed
        assert TurnStats.get(done, "p").manual_discards == 0
        assert TurnStats.get(done, "p").discard_actions == 0
      end
    end
  end

  test "hidden alternatives share a preview that stops before reveal, after earlier deterministic effects" do
    rule =
      Program.sequence([
        Effect.gain_block("p", Quantity.literal(:block, 2)),
        Scry.new("p", count(2))
      ])

    one = state(Zones.new(draw: ["a", "b", "c"], known_top: ["c"]))
    two = state(Zones.new(draw: ["b", "a", "c"], known_top: ["c"]), 999)
    a = Program.preview(one, rule)
    b = Program.preview(two, rule)
    assert a == b
    assert a.status == :requires_chance
    assert a.blocked_effect == Scry.mechanics(Scry.new("p", count(2)))
    assert a.observation.actors["p"].block == 2
    assert a.observation.zones["p"].known_top == ["c"]
    assert a.observation.pending_choice == nil
    assert a.observation.zones["p"].draw_count == 3
  end

  test "known reveal previews exactly, preserves knowledge beyond its window, and resumes draws in original order" do
    catalog = catalog(["a", "b", "c"])
    initial = state(Zones.new(draw: ["a", "b", "c"], known_top: ["c", "b", "a"]))
    rule = Program.sequence([Scry.new("p", count(2)), Effect.draw("p", count(2))])
    {waiting, trace} = Program.run(initial, rule, catalog: catalog)
    preview = Program.preview(initial, rule, catalog: catalog)
    assert preview.observation == State.observe(waiting)
    assert preview.trace == trace
    assert preview.status == :requires_choice
    {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["b"])
    assert Choices.preview(waiting, ["b"]) == %{observation: State.observe(done), trace: trace}
    assert State.zones!(done, "p").hand == ["c", "a"]
    assert State.zones!(done, "p").discard == ["b"]
    assert State.zones!(done, "p").known_top == []
    assert TurnStats.get(done, "p").cards_drawn == 2
  end

  test "discarding a complete reveal makes a subsequent unknown draw a chance boundary" do
    initial = state(Zones.new(draw: ["hidden", "a", "b"]))

    {waiting, _} =
      Program.run(
        initial,
        Program.sequence([Scry.new("p", count(2)), Effect.draw("p", count(1))])
      )

    preview = Choices.preview(waiting, ["b", "a"])
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].discard == ["b", "a"]
    assert preview.observation.zones["p"].known_top == []
    assert preview.observation.zones["p"].hand == []
    assert preview.blocked_effect == Effect.mechanics(Effect.draw("p", count(1)))
    {done, _} = Choices.resolve(waiting, ["b", "a"])
    assert State.zones!(done, "p").hand == ["hidden"]
  end

  test "Scry and Scry-discard facts are distinct from manual discard, with all selected movement before callbacks" do
    c =
      Card.new("special", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(
            :scry_discarded,
            Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 1))
          )
        ]
      )

    catalog = Catalog.new([c, idle()], %{"a" => "special", "b" => "special", "held" => "idle"})

    initial =
      state(Zones.new(draw: ["a", "b"], hand: ["held"])) |> CardAbilities.sync(catalog, "p")

    initial =
      Reactions.register(
        initial,
        "look",
        Trigger.new(:scry, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )

    initial =
      Reactions.register(
        initial,
        "manual",
        Trigger.new(:manual_card_discarded, Effect.lose_hp("p", Quantity.literal(:hp, 9)))
      )

    {waiting, _} = Program.run(initial, Scry.new("p", count(2)), catalog: catalog)
    assert length(waiting.reactions.pending) == 1
    assert Reactions.available(waiting) == []
    assert State.actor!(waiting, "p").block == 0
    {done, _} = Choices.resolve(waiting, ["b", "a"])
    assert State.zones!(done, "p").draw == []
    assert State.zones!(done, "p").discard == ["b", "a"]
    assert length(done.reactions.pending) == 3
    [id] = Reactions.available(done)
    {done, _} = Reactions.resolve(done, id)
    assert State.actor!(done, "p").block == 1
    assert length(Reactions.available(done)) == 2
    assert State.actor!(done, "p").hp == 10
    assert Event.unit(:scry_discarded) == :count
    assert TurnStats.get(done, "p").manual_discards == 0
  end

  test "combat serializes the Scry decision and card completion, exposing revealed mechanics only after the look" do
    own = Target.relative(:self)

    c =
      Card.new(
        "look",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Scry.new(own, count(2)),
          Effect.gain_block(own, Quantity.literal(:block, 2))
        ])
      )

    catalog = Catalog.new([c, idle()], %{"play" => "look", "a" => "idle", "b" => "idle"})
    initial = state(Zones.new(hand: ["play"], draw: ["a", "b"]))
    initial = %{initial | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1
      )

    assert Map.keys(Combat.observe(combat).cards) == ["play"]
    preview = Combat.preview(combat, {:play, Action.play_card("play")})
    assert preview.status == :requires_chance
    {waiting, _} = Combat.step(combat, {:play, Action.play_card("play")})
    assert Enum.sort(Map.keys(Combat.observe(waiting).cards)) == ["a", "b", "play"]
    assert State.actor!(waiting.state, "p").energy == 2
    assert State.actor!(waiting.state, "p").block == 0
    assert State.zones!(waiting.state, "p").playing == ["play"]

    assert Combat.legal_actions(waiting) == [
             {:choose_scry_discards, []},
             {:choose_scry_discards, ["b"]},
             {:choose_scry_discards, ["a"]},
             {:choose_scry_discards, ["b", "a"]}
           ]

    waiting = Codec.decode_combat(Codec.encode_combat(waiting))
    action = {:choose_scry_discards, ["a"]}
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    preview = Combat.preview(waiting, action)
    {done, trace} = Combat.step(waiting, action)
    assert preview == %{observation: Combat.observe(done), trace: trace}
    assert State.actor!(done.state, "p").block == 2
    assert State.zones!(done.state, "p").discard == ["a", "play"]
    assert State.zones!(done.state, "p").playing == []
    assert State.zones!(done.state, "p").known_top == ["b"]
  end

  test "strict decoding rejects altered reveal order, unknown candidates and changed Scry semantics" do
    {waiting, _} = Program.run(state(Zones.new(draw: ["a", "b"])), Scry.new("p", count(2)))

    for selected <- [["a", "b"], ["b", "b"], ["unknown"]] do
      assert_raise ArgumentError, fn -> Choices.resolve(waiting, selected) end
    end

    for candidates <- [["a", "b"], ["unknown"]] do
      bad = %{waiting | pending_choice: %{waiting.pending_choice | candidates: candidates}}
      assert_raise ArgumentError, fn -> Codec.decode_state(Codec.encode_state(bad)) end
    end

    document = Scry.new("p", count(2)) |> Codec.encode_rule() |> :json.decode()

    for {key, value} <- [
          {"reshuffle", true},
          {"remainder_order", "arbitrary"},
          {"discard_limit", "exact"}
        ] do
      bad = put_in(document, ["payload", key], value)

      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    rule = Scry.new(Target.relative(:self), Quantity.event_amount(:count))
    trigger = Trigger.new(:card_discarded, rule, actor: Target.relative(:self))
    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
  end
end
