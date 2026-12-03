defmodule Spire.MentalFortressCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.MentalFortress

  test "16 Python plays compare payment and persistent Power placement without immediate Block" do
    assert Spire.CatalogFixture.verify(MentalFortress, "mental_fortress_card") == 16

    for {card, stacks} <- [{MentalFortress.base(), 1}, {MentalFortress.upgraded(), 2}] do
      catalog = Catalog.new(MentalFortress.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert done.powers["p"]["MentalFortressPower"].stacks == stacks
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "p").block == 0
      assert State.zones!(done, "p").powers == ["copy"]
      assert Reactions.available(done) == []
    end
  end

  test "stacked physical Powers feed Body Slam and absorb Wrath damage before the enemy hit" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGMentalFortress",
        "upgrade" => "BGMentalFortress+",
        "calm" => "BGTranquility+",
        "eruption" => "BGEruption+",
        "slam" => "BGBody Slam+"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["base", "upgrade", "calm", "eruption", "slam"]))

    enemy =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 6)
      ])

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    {combat, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("upgrade")})
    assert combat.state.powers["p"]["MentalFortressPower"].stacks == 3
    assert State.zones!(combat.state, "p").powers == ["base", "upgrade"]
    {queued, _} = Combat.step(combat, {:play, Action.play_card("calm")})
    assert State.actor!(queued.state, "p").block == 0
    [id] = Reactions.available(queued.state)
    {calm, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(queued)), {:reaction, id})
    assert State.actor!(calm.state, "p").block == 3
    {queued, trace} = Combat.step(calm, {:play, Action.play_card("eruption", "e")})
    assert Enum.find(trace, &(&1.op == :hit)).amount == 2
    assert State.stance!(queued.state, "p") == :wrath
    assert State.actor!(queued.state, "p").block == 3
    [id] = Reactions.available(queued.state)
    assert Combat.legal_actions(queued) == [{:reaction, id}]
    {wrath, trace} = Combat.step(queued, {:reaction, id})

    assert Combat.preview(queued, {:reaction, id}) == %{
             observation: Combat.observe(wrath),
             trace: trace
           }

    assert State.actor!(wrath.state, "p").block == 6
    {played, trace} = Combat.step(wrath, {:play, Action.play_card("slam", "e")})
    hit = Enum.find(trace, &(&1.op == :hit))
    assert {hit.base_amount, hit.stance_bonus, hit.amount} == {6, 1, 7}
    assert State.actor!(played.state, "e").hp == 91
    assert State.actor!(played.state, "p").energy == 2
    {done, trace} = Spire.CombatTestHelper.end_turn_and_resolve(played)
    penalty = Enum.find(trace, &(&1.op == :damage and &1.target == "p"))
    assert {penalty.amount, penalty.block_consumed, penalty.hp_lost} == {1, 1, 0}
    enemy_hit = Enum.find(trace, &(&1.op == :hit and &1.source == "e"))
    assert {enemy_hit.amount, enemy_hit.block_consumed, enemy_hit.hp_lost} == {6, 5, 1}
    assert State.actor!(done.state, "p").hp == 9
    assert State.actor!(done.state, "p").block == 0
    assert State.zones!(done.state, "p").powers == ["base", "upgrade"]
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end
end
