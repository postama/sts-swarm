defmodule Spire.DrawBranchTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    CardMove,
    CardRef,
    Catalog,
    Codec,
    DrawBranch,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  defp rule do
    DrawBranch.new(
      "p",
      CardFilter.kind(:skill),
      Effect.gain_block("p", Quantity.literal(:block, 2))
    )
  end

  defp build(kind, callback \\ nil) do
    drawn =
      Card.new("drawn", Quantity.literal(:energy, 0), kind, Program.sequence([]),
        on_draw: callback
      )

    catalog = Catalog.new([drawn], %{"d" => "drawn"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(draw: ["d"], known_top: ["d"]))

    {state, catalog}
  end

  test "240 actual Python probe plays verify card kinds, blocked draws, reshuffles and Block bonuses" do
    own = Target.relative(:self)

    body =
      DrawBranch.new(
        own,
        CardFilter.kind(:skill),
        Effect.gain_card_block(own, Quantity.literal(:block, 1))
      )

    card = Card.new("probe", Quantity.literal(:energy, 0), :skill, body)
    assert Spire.DrawBranchFixture.verify([card], "draw_branch") == 240
  end

  test "actual drawn traits select the branch after mandatory movement, before ordinary abilities" do
    for kind <- [:attack, :skill, :power, :status, :curse] do
      callback = CardMove.new(Target.relative(:self), CardRef.relative(:source), :hand, :exhaust)
      {initial, catalog} = build(kind, callback)

      initial =
        Reactions.register(
          initial,
          "draw-ability",
          Trigger.new(:card_drawn, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
        )

      {done, trace} = Program.run(initial, rule(), catalog: catalog)
      assert State.zones!(done, "p").hand == []
      assert State.zones!(done, "p").exhaust == ["d"]
      assert State.actor!(done, "p").block == if(kind == :skill, do: 2, else: 0)
      assert State.actor!(done, "p").energy == 0
      assert length(Reactions.available(done)) == 1

      assert Program.preview(initial, rule(), catalog: catalog) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_rule(Codec.encode_rule(rule())) == rule()
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "unknown draw previews reveal neither kind nor branch outcome" do
    for kind <- [:skill, :attack] do
      {initial, catalog} = build(kind)
      initial = State.put_zones(initial, "p", Zones.new(draw: ["d"]))
      preview = Program.preview(initial, rule(), catalog: catalog)
      assert preview.status == :requires_chance
      assert preview.trace == []
      assert preview.observation.actors["p"].block == 0
      assert preview.blocked_effect.examines == :actually_drawn_card
      assert preview.blocked_effect.filter == %{op: :kind, kind: :skill}
    end
  end

  test "blocked and empty draws take the unmatched branch, even if a Skill is already held" do
    {initial, catalog} = build(:skill)

    rule =
      DrawBranch.new(
        "p",
        CardFilter.kind(:skill),
        Effect.gain_block("p", Quantity.literal(:block, 2)),
        Effect.gain_energy("p", Quantity.literal(:energy, 1))
      )

    for zones <- [Zones.new(hand: ["d"]), Zones.new(draw: ["d"], draw_blocked: true)] do
      state = State.put_zones(initial, "p", zones)
      {done, _} = Program.run(state, rule, catalog: catalog)
      assert State.actor!(done, "p").block == 0
      assert State.actor!(done, "p").energy == 1
    end

    assert_raise ArgumentError, fn -> Program.run(initial, rule) end
  end

  test "a lethal mandatory callback prevents the subsequent matched branch" do
    callback = Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 10))
    {initial, catalog} = build(:skill, callback)
    {done, _} = Program.run(initial, rule(), catalog: catalog, combat: true)
    assert State.outcome(done) == :lost
    assert State.actor!(done, "p").block == 0
  end

  test "matched branches bind the actual physical copy and nested draws retain their own scope" do
    drawn = CardRef.relative(:drawn)
    move = CardMove.new("p", drawn, :hand, :discard)
    inner = DrawBranch.new("p", CardFilter.all([]), move)
    rule = DrawBranch.new("p", CardFilter.all([]), Program.sequence([inner, move]))
    rule = Program.bind_targets(rule, %{drawn_card: "unrelated"})
    {state, catalog} = build(:skill)
    catalog = Catalog.new(Map.values(catalog.definitions), %{"d" => "drawn", "second" => "drawn"})

    state =
      State.put_zones(state, "p", Zones.new(draw: ["second", "d"], known_top: ["d", "second"]))

    {done, _} = Program.run(state, rule, catalog: catalog)
    assert State.zones!(done, "p").hand == []
    assert State.zones!(done, "p").discard == ["second", "d"]
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert Codec.decode_state(Codec.encode_state(done)) == done

    for zones <- [Zones.new(), Zones.new(draw: ["d"], draw_blocked: true)] do
      {done, _} = Program.run(State.put_zones(state, "p", zones), rule, catalog: catalog)
      assert State.zones!(done, "p") == zones
    end
  end
end
