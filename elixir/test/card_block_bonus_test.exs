defmodule Spire.CardBlockBonusTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Resolver,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  defp initial(block \\ 0) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: 6, block: block),
      "e" => Actor.new(:enemy, 100, 100)
    })
  end

  defp bonus(state, key, stacks) do
    power = Power.new(key, [], card_block_bonus: Quantity.as(:block, Quantity.power(:stacks)))

    elem(
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, stacks))
      ),
      0
    )
  end

  test "actual Python card fixtures cover stacked bonuses and official cap corrections" do
    for {module, name, count} <- [
          {Cards.DefendGreen, "defend_green", 64},
          {Cards.Deflect, "deflect", 64},
          {Cards.Blur, "blur", 64},
          {Cards.Wallop, "wallop", 384},
          {Cards.Entrench, "entrench", 224}
        ] do
      assert Spire.CatalogFixture.verify(module, name <> "_block_bonus") == count
    end
  end

  test "passive card quantities stack, stay owner scoped, and leave ordinary abilities unchanged" do
    state = initial() |> bonus("one", 1) |> bonus("two", 2)
    assert Power.card_block_bonus(state, "p") == 3
    assert Power.card_block_bonus(state, "e") == 0

    {ordinary, ordinary_result} =
      Resolver.resolve(state, Effect.gain_block("p", Quantity.literal(:block, 1)))

    assert ordinary_result.block_gained == 1
    effect = Effect.gain_card_block("p", Quantity.literal(:block, 1))
    {next, result} = Resolver.resolve(ordinary, effect)
    assert result.amount == 4
    assert State.actor!(next, "p").block == 5
    assert Codec.decode_rule(Codec.encode_rule(effect)) == effect
    assert Codec.decode_state(Codec.encode_state(next)) == next
    assert Effect.mechanics(effect).amount.op == :add

    assert Power.mechanics(state.powers["p"]["one"].definition) ==
             Power.mechanics(state.powers["p"]["two"].definition)
  end

  test "card grant cap and actual gain share the ordinary consequence path" do
    state = initial(19) |> bonus("bonus", 3)

    {capped, result} =
      Resolver.resolve(state, Effect.gain_card_block("p", Quantity.literal(:block, 2)))

    assert {result.amount, result.block_gained, State.actor!(capped, "p").block} == {5, 1, 20}
    {_, full} = Resolver.resolve(capped, Effect.gain_card_block("p", Quantity.literal(:block, 0)))
    assert {full.amount, full.block_gained} == {3, 0}
  end

  test "existing ordinary, separate, repeated, and multiplied card grants use the modifier" do
    for {key, held, block, expected} <- [
          {"BGDefend_G", [], 0, 3},
          {"BGDeflect", [], 0, 3},
          {"BGBlur", [], 0, 4},
          {"BGRage", ["a", "b"], 0, 6},
          {"BGSpiritShield", ["a", "b"], 0, 6},
          {"BGSecond Wind", ["skill-a", "skill-b"], 0, 6},
          {"BGEntrench+", [], 3, 6}
        ] do
      copies =
        Map.new(["a", "b"], &{&1, "BGStrike_R"})
        |> Map.merge(%{"card" => key, "skill-a" => "BGDefend_R", "skill-b" => "BGDefend_R"})

      catalog = Catalog.new(Cards.definitions(), copies)

      state =
        initial(block)
        |> bonus("bonus", 2)
        |> State.put_zones("p", Zones.new(hand: ["card" | held]))

      {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card("card"))
      assert State.actor!(next, "p").block == expected, key

      assert CardPlay.preview(state, catalog, "p", Action.play_card("card")) == %{
               observation: State.observe(next),
               trace: trace
             }
    end
  end

  test "conditional printed grants each get a bonus, while absent branches do not" do
    own = Target.relative(:self)
    effect = Effect.gain_card_block(own, Quantity.literal(:block, 1))
    rule = Program.sequence([effect, effect]) |> Program.bind_targets(%{self: "p"})
    state = initial() |> bonus("bonus", 2)
    {next, _} = Program.run(state, rule)
    assert State.actor!(next, "p").block == 6
  end
end
