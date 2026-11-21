defmodule Spire.BeforeDrawTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    Scry,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  defp build(known \\ true) do
    keep =
      Card.new("keep", Quantity.literal(:energy, 0), :skill, Program.sequence([]), retain: true)

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([keep, idle], %{"held" => "keep", "a" => "idle", "b" => "idle", "c" => "idle"})

    zones =
      Zones.new(
        hand: ["held"],
        draw: ["a", "b", "c"],
        known_top: if(known, do: ["c", "b", "a"], else: [])
      )

    state =
      State.new(
        %{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 5),
          "e" => Actor.new(:enemy, 40, 40)
        },
        42
      )
      |> State.put_zones("p", zones)

    state = %{
      state
      | die: %Die{initial: 4, face: 4, locked: true},
        turn_stats: %{"p" => TurnStats.new(cards_played: 2)}
    }

    state =
      state
      |> Reactions.register(
        "before",
        Trigger.new(
          :turn_start_before_draw,
          Program.sequence([
            Scry.new("p", Quantity.literal(:count, 2)),
            Effect.gain_strength("p", Quantity.literal(:strength, 1))
          ]),
          actor: "p",
          max_per_turn: 1
        )
      )
      |> Reactions.register(
        "ordinary",
        Trigger.new(
          :turn_start,
          Effect.gain_block("p", Quantity.as(:block, Quantity.resource("p", :hand_count))),
          actor: "p"
        )
      )

    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
      phase: :play,
      turn: 1,
      hand_size: 2
    )
  end

  test "reset, before-draw decision, normal draw, shared die and ordinary start abilities remain separate" do
    initial = build()
    preview = Combat.preview(initial, :end_turn)
    {before, trace} = Combat.step(initial, :end_turn)
    assert preview == %{observation: Combat.observe(before), trace: trace}
    assert before.phase == :draw
    assert before.turn == 2
    assert State.actor!(before.state, "p").block == 0
    assert State.actor!(before.state, "p").energy == 3
    assert TurnStats.get(before.state, "p").cards_played == 0
    assert State.zones!(before.state, "p").hand == ["held"]
    assert before.state.die == %Die{}
    assert before.state.rng == initial.state.rng
    [id] = Reactions.available(before.state)
    assert Enum.find(before.state.reactions.pending, &(&1.id == id)).trigger == "before"
    before = Codec.decode_combat(Codec.encode_combat(before))
    {choosing, trace} = Combat.step(before, {:reaction, id})

    assert Combat.preview(before, {:reaction, id}) == %{
             observation: Combat.observe(choosing),
             trace: trace,
             status: :requires_choice
           }

    assert choosing.phase == :draw
    assert choosing.state.pending_choice.candidates == ["c", "b"]
    assert State.actor!(choosing.state, "p").strength == 0
    assert State.zones!(choosing.state, "p").hand == ["held"]
    assert choosing.state.die.face == nil
    assert Enum.all?(Combat.legal_actions(choosing), &match?({:choose_scry_discards, _}, &1))
    choosing = Codec.decode_combat(Codec.encode_combat(choosing))
    preview = Combat.preview(choosing, {:choose_scry_discards, ["b"]})
    assert preview.status == :requires_chance
    assert preview.observation.phase == :roll
    assert preview.observation.state.zones["p"].hand == ["held", "c", "a"]
    assert preview.observation.state.actors["p"].strength == 1
    assert preview.observation.state.die.face == nil
    {after_draw, trace} = Combat.step(choosing, {:choose_scry_discards, ["b"]})
    assert after_draw.phase == :play
    assert after_draw.state.die.locked
    assert State.zones!(after_draw.state, "p").hand == ["held", "c", "a"]
    assert State.zones!(after_draw.state, "p").discard == ["b"]

    assert Enum.find_index(trace, &(&1.op == :draw)) <
             Enum.find_index(trace, &(&1.op == :roll_die))

    [ordinary] = Reactions.available(after_draw.state)

    assert Enum.find(after_draw.state.reactions.pending, &(&1.id == ordinary)).trigger ==
             "ordinary"

    {ready, _} = Combat.step(after_draw, {:reaction, ordinary})
    assert State.actor!(ready.state, "p").block == 3
    assert ready.state.rng != choosing.state.rng
  end

  test "an unknown before-draw inspection previews no normal draw, new die face or hidden card" do
    {before, _} = Combat.step(build(false), :end_turn)
    [id] = Reactions.available(before.state)
    preview = Combat.preview(before, {:reaction, id})
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :scry
    assert preview.observation.phase == :draw
    assert preview.observation.state.zones["p"].hand == ["held"]
    assert preview.observation.state.zones["p"].known_top == []
    assert preview.observation.state.die.face == nil
    refute Enum.any?(preview.trace, &(&1.op in [:draw, :roll_die]))
    {choosing, _} = Combat.step(before, {:reaction, id})
    assert choosing.state.pending_choice.candidates == ["c", "b"]
    assert choosing.state.rng == before.state.rng
  end

  test "before-draw usage limits rearm each turn and empty Scry does not suppress normal reshuffle/draw" do
    {before, _} = Combat.step(build(), :end_turn)
    [id] = Reactions.available(before.state)
    {choosing, _} = Combat.step(before, {:reaction, id})
    {after_draw, _} = Combat.step(choosing, {:choose_scry_discards, ["b"]})
    [id] = Reactions.available(after_draw.state)
    {ready, _} = Combat.step(after_draw, {:reaction, id})
    {ending, _} = Combat.step(ready, :end_turn)
    {ending, _} = Combat.step(ending, {:discard, "c"})
    {before, _} = Combat.step(ending, {:discard, "a"})
    assert before.turn == 3
    assert before.phase == :draw
    assert State.zones!(before.state, "p").draw == []
    [id] = Reactions.available(before.state)
    preview = Combat.preview(before, {:reaction, id})
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :draw
    assert preview.observation.state.actors["p"].strength == 2
    {after_draw, trace} = Combat.step(before, {:reaction, id})
    assert length(State.zones!(after_draw.state, "p").hand) == 3
    assert State.actor!(after_draw.state, "p").strength == 2
    assert Enum.any?(trace, &match?(%{op: :scry, cards: []}, &1))
    assert Enum.any?(trace, &match?(%{op: :draw, reshuffles: 1}, &1))
    assert Codec.decode_combat(Codec.encode_combat(after_draw)) == after_draw
  end

  test "the new phase schema rejects old envelope versions rather than changing resume timing silently" do
    {before, _} = Combat.step(build(), :end_turn)
    encoded = Codec.encode_combat(before)
    document = :json.decode(encoded)
    assert document["schema_version"] == 5
    old = Map.put(document, "schema_version", 4)

    assert_raise ArgumentError, fn ->
      Codec.decode_combat(IO.iodata_to_binary(:json.encode(old)))
    end
  end
end
