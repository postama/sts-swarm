defmodule Spire.DarkEmbraceCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.DarkEmbrace

  @fixtures __DIR__
            |> Path.join("fixtures/dark_embrace_card.json")
            |> File.read!()
            |> :json.decode()

  test "four Python card sequences agree on cost, placement, combined stacks and Exhaust draws" do
    for example <- @fixtures["cases"] do
      key = example["key"]
      copies = Enum.map(1..example["copies"], &("power-" <> Integer.to_string(&1)))
      catalog = Catalog.new(DarkEmbrace.definitions(), Map.new(copies, &{&1, key}))

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: copies ++ ["source"], draw: example["draw"]))

      # Standalone CardPlay installs intrinsic abilities for every physical card in its zones.
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

      catalog =
        Catalog.new(
          DarkEmbrace.definitions() ++ [idle],
          Map.merge(catalog.copies, Map.new(["source" | example["draw"]], &{&1, "idle"}))
        )

      played =
        Enum.reduce(copies, initial, fn copy, state ->
          action = Action.play_card(copy)
          {next, trace} = CardPlay.play(state, catalog, "p", action)

          assert CardPlay.preview(state, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        end)

      assert State.actor!(played, "p").energy == example["after_energy"]
      assert length(State.zones!(played, "p").powers) == example["active_power_count"]
      assert played.powers["p"]["BGDark Embrace"].stacks == example["stacks"]
      {queued, _} = CardMove.resolve(played, CardMove.new("p", "source", :hand, :exhaust))
      [id] = Reactions.available(queued)
      {drawn, _} = Reactions.resolve(queued, id)
      assert State.zones!(drawn, "p").hand == example["after_hand"]
      assert State.zones!(drawn, "p").draw == example["after_draw"]
      assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
      assert Codec.decode_state(Codec.encode_state(queued)) == queued
    end
  end

  test "actual stacked Power cards preserve Ethereal-triggered draws through the discard step" do
    own = Target.relative(:self)

    ethereal =
      Card.new("ethereal", Quantity.literal(:energy, 0), :status, Program.sequence([]),
        ethereal: true
      )

    drawn =
      Card.new("drawn", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
        ethereal: true,
        intrinsic: [Trigger.new(:card_turn_end, Effect.lose_hp(own, Quantity.literal(:hp, 3)))]
      )

    normal = Card.new("normal", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(
        DarkEmbrace.definitions() ++ [ethereal, drawn, normal],
        %{
          "base" => "BGDark Embrace",
          "up" => "BGDark Embrace+",
          "ethereal" => "ethereal",
          "new-a" => "drawn",
          "new-b" => "drawn",
          "normal" => "normal"
        }
      )

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "ethereal", "normal"]))

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    zones = %{State.zones!(combat.state, "p") | draw: ["new-a", "new-b"]}

    state =
      combat.state
      |> State.put_zones("p", zones)
      |> CardAbilities.sync(catalog, "p")
      |> Reactions.register(
        "enemy-boundary",
        Trigger.new(:enemy_turn_start, Program.sequence([]))
      )

    combat = %{combat | state: state}
    {combat, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("up")})
    assert combat.state.powers["p"]["BGDark Embrace"].stacks == 2
    assert State.zones!(combat.state, "p").powers == ["base", "up"]
    {combat, _} = Combat.step(combat, :end_turn)
    [id] = Reactions.available(combat.state)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    [id] = Reactions.available(combat.state)
    assert Combat.preview(combat, {:reaction, id}).status == :requires_chance
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert combat.end_protected == ["new-a", "new-b"]
    assert Combat.legal_actions(combat) == [{:discard, "normal"}]
    {combat, _} = Combat.step(combat, {:discard, "normal"})
    assert State.zones!(combat.state, "p").hand == ["new-b", "new-a"]
    assert State.zones!(combat.state, "p").retained == []
    assert State.zones!(combat.state, "p").exhaust == ["ethereal"]
    assert State.actor!(combat.state, "p").hp == 10
  end
end
