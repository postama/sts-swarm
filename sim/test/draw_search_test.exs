defmodule Spire.DrawSearchTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    CardMove,
    CardRef,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    State,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/draw_search.json") |> File.read!() |> :json.decode()
  @kinds %{
    "attack" => :attack,
    "skill" => :skill,
    "power" => :power,
    "status" => :status,
    "curse" => :curse
  }

  defp state(draw, options \\ []) do
    State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
    |> State.put_zones("p", Zones.new([draw: draw] ++ options))
  end

  defp search(body, options \\ []) do
    one = Quantity.literal(:count, 1)
    ChooseCards.new("p", :draw, one, one, body, options)
  end

  test "80 actual source search candidate sets match kinds and eligibility without exposing pile order" do
    assert length(@fixtures["cases"]) == 80

    for ex <- @fixtures["cases"] do
      probe =
        Card.new(
          "probe",
          Quantity.literal(:energy, 2),
          Map.fetch!(@kinds, ex["kind"]),
          Program.sequence([]),
          copyable: ex["copyable"],
          replayable: ex["replayable"],
          playable: ex["playable"]
        )

      anchor = Card.new("anchor", Quantity.literal(:energy, 0), :power, Program.sequence([]))
      catalog = Catalog.new([probe, anchor], %{"probe" => "probe", "anchor" => "anchor"})
      initial = state(ex["draw"])
      rule = search(Program.sequence([]), filter: CardFilter.replay_eligible())
      preview = Program.preview(initial, rule, catalog: catalog)
      assert preview.status == :requires_chance
      assert preview.blocked_effect.unknown_contents
      assert preview.trace == []
      assert preview.observation == State.observe(initial)

      {waiting, _} =
        Program.run(initial, Codec.decode_rule(Codec.encode_rule(rule)), catalog: catalog)

      assert Choices.available(waiting) == Enum.map(ex["candidates"], &[&1])
      assert State.zones!(waiting, "p").known_draw == ["anchor", "probe"]
      assert State.zones!(waiting, "p").known_top == []
      assert State.zones!(waiting, "p").draw == ex["draw"]
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    end
  end

  test "hidden pile permutations produce the same searched observation and deterministic selection" do
    card = Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"a" => card.key, "b" => card.key, "c" => card.key})
    rule = search(CardMove.new("p", CardRef.relative(:chosen), :draw, :hand))

    results =
      for draw <- [["c", "a", "b"], ["b", "c", "a"]] do
        {waiting, _} = Program.run(state(draw), rule, catalog: catalog)
        assert Choices.available(waiting) == [["a"], ["b"], ["c"]]
        {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["b"])
        assert State.zones!(done, "p").hand == ["b"]
        assert State.zones!(done, "p").draw == draw -- ["b"]
        assert State.zones!(done, "p").known_draw == ["a", "c"]
        preview = Choices.preview(waiting, ["b"])
        assert preview.observation == State.observe(done)

        combat =
          Combat.new(
            %{waiting | die: %Spire.Die{initial: 3, face: 3, locked: true}},
            catalog,
            "p",
            ["e"],
            %{"e" => Program.sequence([])},
            phase: :play,
            turn: 1
          )

        assert Enum.sort(Map.keys(Combat.observe(combat).cards)) == ["a", "b", "c"]
        State.observe(waiting)
      end

    assert hd(results) == List.last(results)
  end

  test "searching contents does not authorize an ordered draw preview" do
    card = Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"a" => card.key, "b" => card.key, "c" => card.key})
    body = CardMove.new("p", CardRef.relative(:chosen), :draw, :hand)
    rule = search(body, after_selection: Effect.draw("p", Quantity.literal(:count, 1)))
    {waiting, _} = Program.run(state(["a", "b", "c"]), rule, catalog: catalog)
    preview = Choices.preview(waiting, ["a"])
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :draw
    assert preview.observation.zones["p"].hand == ["a"]
    assert preview.observation.zones["p"].known_draw == ["b", "c"]
    {done, _} = Choices.resolve(waiting, ["a"])
    assert State.zones!(done, "p").hand == ["a", "c"]
    assert State.zones!(done, "p").known_draw == ["b"]
  end

  test "top insertion and removal keep contents separate from order; malformed knowledge is rejected" do
    initial = state(["a", "b"], known_draw: ["a", "b"], hand: ["c"])
    {added, _} = CardMove.resolve(initial, CardMove.new("p", "c", :hand, :draw))
    assert State.zones!(added, "p").known_top == ["c"]
    assert State.zones!(added, "p").known_draw == ["a", "b", "c"]
    {done, _} = CardMove.resolve(added, CardMove.new("p", "b", :draw, :discard))
    assert State.zones!(done, "p").known_top == ["c"]
    assert State.zones!(done, "p").known_draw == ["a", "c"]
    assert_raise ArgumentError, fn -> Zones.new(draw: ["a", "b"], known_draw: ["b", "a"]) end
    assert_raise ArgumentError, fn -> Zones.new(draw: ["a"], known_draw: ["b"]) end
    assert_raise ArgumentError, fn -> Zones.new(draw: ["a"], known_draw: ["a", "a"]) end

    bad =
      :json.decode(Codec.encode_state(initial))
      |> put_in(["payload", "zones", "p", "known_draw"], ["b", "a"])

    assert_raise ArgumentError, fn ->
      Codec.decode_state(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end

  test "inline Scry movement clears only the moved copy's unordered knowledge" do
    weave = Spire.Content.BoardGame.Cards.Weave.base()
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([weave, idle], %{"weave" => weave.key, "tail" => idle.key})
    initial = state(["tail", "weave"], known_draw: ["tail", "weave"])
    rule = Spire.Scry.new("p", Quantity.literal(:count, 1))
    {waiting, _} = Program.run(initial, rule, catalog: catalog)
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["weave"])
    assert State.zones!(done, "p").known_draw == ["tail"]
    assert State.zones!(done, "p").draw == ["tail"]
    assert State.zones!(done, "p").discard == ["weave"]
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end
end
