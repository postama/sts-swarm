defmodule Spire.BarricadeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Power,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "16 actual card plays preserve Python's flag and physical Power lifecycle" do
    assert Spire.CatalogFixture.verify(Cards.Barricade, "barricade_card") == 16
    assert Powers.fetch!("Barricade") == Powers.Barricade.definition()
    for card <- Cards.Barricade.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "leftover Block survives successive enemy attacks and turn resets without multiplication" do
    catalog = Catalog.new(Cards.definitions(), %{"base" => "BGBarricade", "up" => "BGBarricade+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6, block: 20),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["base", "up"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(
        initial,
        catalog,
        "p",
        ["e"],
        %{
          "e" =>
            Program.hits(Target.relative(:self), [Target.relative(:target)], [
              Quantity.literal(:damage, 3)
            ])
        },
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {one, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {ready, _} = Combat.step(one, {:play, Action.play_card("up")})
    assert State.actor!(ready.state, "p").energy == 3
    assert ready.state.powers["p"]["Barricade"].stacks == 1
    assert State.zones!(ready.state, "p").powers == ["base", "up"]

    Enum.reduce([17, 14, 11], ready, fn expected, current ->
      {next, trace} = Combat.step(current, :end_turn)
      assert next.phase == :play
      assert State.actor!(next.state, "p").block == expected
      assert State.actor!(next.state, "p").hp == 10
      assert State.actor!(next.state, "p").energy == 3
      reset = Enum.find(trace, &(&1.op == :turn_reset))
      assert reset.before.block == expected
      assert reset.after.block == expected
      assert Codec.decode_combat(Codec.encode_combat(next)) == next
      assert State.zones!(next.state, "p").powers == ["base", "up"]
      next
    end)
  end

  test "the base costs two, the upgrade costs one, and neither grants immediate Block" do
    for {card, cost} <- [{Cards.Barricade.base(), 2}, {Cards.Barricade.upgraded(), 1}] do
      catalog = Catalog.new(Cards.Barricade.definitions(), %{"c" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: cost - 1, block: 5),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      refute Action.play_card("c") in CardPlay.legal_actions(initial, catalog, "p")
      funded = State.put_actor(initial, "p", Actor.new(:player, 10, 10, energy: cost, block: 5))
      {next, trace} = CardPlay.play(funded, catalog, "p", Action.play_card("c"))
      assert State.actor!(next, "p").block == 5
      assert State.actor!(next, "p").energy == 0
      assert Power.retained_on_reset(next, "p", :block) > 0

      assert CardPlay.preview(funded, catalog, "p", Action.play_card("c")) == %{
               observation: State.observe(next),
               trace: trace
             }
    end
  end

  test "retention does not prevent direct HP loss or Shame's explicit Block loss" do
    catalog = Catalog.new(Cards.definitions(), %{"shame" => "BGShame"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 5),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["shame"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {state, _} =
      Spire.PowerChange.resolve(
        state,
        Spire.PowerChange.new(
          :apply_power,
          "p",
          Powers.Barricade.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {state, _} = Program.run(state, Spire.Effect.lose_hp("p", Quantity.literal(:hp, 2)))
    assert State.actor!(state, "p").hp == 8
    assert State.actor!(state, "p").block == 5

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1
      )

    {waiting, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(waiting)
    {waiting, _} = Combat.step(waiting, {:reaction, id})
    assert State.actor!(waiting.state, "p").block == 4
    {done, _} = Combat.step(waiting, {:discard, "shame"})
    assert State.actor!(done.state, "p").block == 4
    assert State.actor!(done.state, "p").hp == 8
  end
end
