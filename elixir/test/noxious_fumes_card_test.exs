defmodule Spire.NoxiousFumesCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    EnemyLayout,
    Program,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.NoxiousFumes

  test "16 Python plays compare both costs and placement with different persistent Power definitions" do
    assert Spire.CatalogFixture.verify(NoxiousFumes, "noxious_fumes_card") == 16
    assert Cards.fetch!("BGNoxiousFumes") == NoxiousFumes.base()
    assert Cards.fetch!("BGNoxiousFumes+") == Card.upgraded(NoxiousFumes.base())
    assert NoxiousFumes.upgraded().upgrade == nil

    for card <- NoxiousFumes.definitions() do
      catalog = Catalog.new(NoxiousFumes.definitions(), %{"copy" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy") in CardPlay.legal_actions(state, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      end
    end
  end

  test "base and upgrade coexist, persist and offer independently ordered enemy and row choices next turn" do
    catalog =
      Catalog.new(NoxiousFumes.definitions(), %{
        "base" => "BGNoxiousFumes",
        "up" => "BGNoxiousFumes+"
      })

    enemies = for i <- 0..3, into: %{}, do: {"e#{i}", Actor.new(:enemy, 100, 100)}

    state =
      State.new(Map.put(enemies, "p", Actor.new(:player, 10, 10)))
      |> State.put_zones("p", Zones.new(draw: ["base", "up"]))
      |> EnemyLayout.put_row("e2", 1)
      |> EnemyLayout.put_row("e3", 2)
      |> EnemyLayout.put_boss("e3")

    patterns = Map.new(Map.keys(enemies), &{&1, Program.sequence([])})

    {combat, _} =
      Combat.start(Combat.new(state, catalog, "p", Map.keys(enemies), patterns, hand_size: 2))

    combat =
      Enum.reduce(["base", "up"], combat, fn copy, current ->
        {next, trace} = Combat.step(current, {:play, Action.play_card(copy)})

        assert Combat.preview(current, {:play, Action.play_card(copy)}) == %{
                 observation: Combat.observe(next),
                 trace: trace
               }

        next
      end)

    assert combat.state.poison == %{}
    assert State.actor!(combat.state, "p").energy == 1
    assert State.zones!(combat.state, "p").powers == ["base", "up"]
    assert combat.state.powers["p"]["BGNoxiousFumes"].stacks == 1
    assert combat.state.powers["p"]["BGNoxiousFumesAOE"].stacks == 1
    {next, _} = Combat.step(combat, :end_turn)
    assert next.turn == 2
    assert next.state.die.locked
    assert length(Reactions.available(next.state)) == 2

    for order <- [[:enemy, :enemy_row], [:enemy_row, :enemy]] do
      done =
        Enum.reduce(order, next, fn scope, current ->
          reaction = Enum.find(current.state.reactions.pending, &(&1.body.scope == scope))
          {waiting, _} = Combat.step(current, {:reaction, reaction.id})
          target = if scope == :enemy, do: "e2", else: "e0"
          assert {:choose_enemy, target} in Combat.legal_actions(waiting)
          action = {:choose_enemy, target}

          {resolved, trace} =
            Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), action)

          assert Combat.preview(waiting, action) == %{
                   observation: Combat.observe(resolved),
                   trace: trace
                 }

          resolved
        end)

      assert done.phase == :play
      assert done.state.poison == %{"e0" => 1, "e1" => 1, "e2" => 1, "e3" => 1}
      assert State.zones!(done.state, "p").powers == ["base", "up"]
      assert TurnStats.get(done.state, "p").cards_played == 0
    end
  end
end
