defmodule Spire.DrawKnowledgeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardAbilities,
    CardMove,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Resolver,
    State,
    Target,
    Trigger,
    Zones
  }

  defp state(zones, seed \\ 42),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)},
        seed
      )
      |> State.put_zones("p", zones)

  defp draw(count), do: Effect.draw("p", Quantity.literal(:count, count))

  test "public placement reveals just the known top prefix and makes the next draw exact" do
    a = state(Zones.new(draw: ["hidden-a", "hidden-b"], discard: ["known"]))
    b = state(Zones.new(draw: ["hidden-b", "hidden-a"], discard: ["known"]), 99)
    rule = Program.sequence([CardMove.new("p", "known", :discard, :draw), draw(1)])
    preview = Program.preview(a, rule)
    assert preview == Program.preview(b, rule)
    assert preview.observation.zones["p"].hand == ["known"]
    assert preview.observation.zones["p"].known_top == []
    refute Map.has_key?(preview, :status)
    {next, trace} = Program.run(a, rule)
    assert preview == %{observation: State.observe(next), trace: trace}
    assert next.rng == a.rng
  end

  test "mixed draws expose the known deterministic prefix and stop before the unknown remainder" do
    a = state(Zones.new(draw: ["x", "y", "a", "b"], known_top: ["b", "a"]))
    b = state(Zones.new(draw: ["y", "x", "a", "b"], known_top: ["b", "a"]), 99)
    effect = draw(3)
    preview = Program.preview(a, effect)
    assert preview == Program.preview(b, effect)
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].hand == ["b", "a"]
    assert preview.observation.zones["p"].draw_count == 2
    assert preview.blocked_effect.amount.value == 1
    assert [%{op: :draw, amount: 2, drawn: 2, cards: ["b", "a"]}] = preview.trace
    {prefix, _} = Resolver.resolve(a, draw(2))
    assert preview.observation == State.observe(prefix)
    assert Resolver.preview(a, effect).known_prefix.cards == ["b", "a"]
    assert State.zones!(a, "p").known_top == ["b", "a"]
  end

  test "overdraw of an entirely known pile and blocked draws need no chance" do
    initial = state(Zones.new(draw: ["a", "b"], known_top: ["b", "a"]))

    for blocked <- [false, true] do
      s = State.put_zones(initial, "p", %{State.zones!(initial, "p") | draw_blocked: blocked})
      {next, trace} = Program.run(s, draw(5))
      assert Program.preview(s, draw(5)) == %{observation: State.observe(next), trace: trace}
      assert next.rng == s.rng
      assert State.zones!(next, "p").known_top == if(blocked, do: ["b", "a"], else: [])
    end
  end

  test "moving known draw cards maintains knowledge while unknown-source moves stop previews" do
    s = state(Zones.new(draw: ["hidden", "a", "b"], known_top: ["b", "a"]))
    known_move = CardMove.new("p", "a", :draw, :hand)
    {next, trace} = Program.run(s, known_move)
    assert Program.preview(s, known_move) == %{observation: State.observe(next), trace: trace}
    assert State.zones!(next, "p").known_top == ["b"]

    assert Program.preview(s, CardMove.new("p", "hidden", :draw, :hand)).status ==
             :requires_chance

    {reordered, _} = Program.run(s, CardMove.new("p", "a", :draw, :draw))
    assert State.zones!(reordered, "p").known_top == ["a", "b"]
  end

  test "reshuffling forgets prior positions but a known last copy is inferable; worker knowledge is strict" do
    initial = state(Zones.new(draw: ["known"], known_top: ["known"], discard: ["a", "b"]))
    {next, _} = Program.run(initial, draw(2))
    assert State.zones!(next, "p").known_top == State.zones!(next, "p").draw
    assert State.zones!(next, "p").known_draw == State.zones!(next, "p").draw
    assert length(State.zones!(next, "p").draw) == 1
    assert Codec.decode_state(Codec.encode_state(initial)) == initial
    doc = Codec.encode_state(initial) |> :json.decode()
    bad = put_in(doc, ["payload", "zones", "p", "known_top"], ["a"])

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
    end

    assert_raise ArgumentError, fn -> Zones.new(draw: ["a", "b"], known_top: ["a"]) end
  end

  test "known top card mechanics become visible while hidden intrinsic definitions stay private" do
    owner = Target.relative(:self)

    c =
      Card.new("hook", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(:card_drawn, Effect.gain_block(owner, Quantity.literal(:block, 1)))
        ]
      )

    catalog = Catalog.new([c], %{"known" => "hook", "hidden" => "hook"})

    s =
      state(Zones.new(draw: ["hidden", "known"], known_top: ["known"]))
      |> CardAbilities.sync(catalog, "p")

    assert map_size(State.observe(s).reactions.triggers) == 1
    combat = Combat.new(s, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    assert Map.keys(Combat.observe(combat).cards) == ["known"]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end
end
