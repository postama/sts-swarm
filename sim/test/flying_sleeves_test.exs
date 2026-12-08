defmodule Spire.FlyingSleevesTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Resolver,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.FlyingSleeves

  test "96 Python plays compare grouped hits, modifiers, Block absorption and cleanup" do
    assert Spire.CatalogFixture.verify(FlyingSleeves, "flying_sleeves") == 96
  end

  test "actually Retaining keeps the copy without adding a damage bonus or consuming tokens per hit" do
    for {card, count} <- [{FlyingSleeves.base(), 2}, {FlyingSleeves.upgraded(), 3}] do
      catalog = Catalog.new(FlyingSleeves.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: 2, weak: 2),
          "e" => Actor.new(:enemy, 40, 40, block: 1, vulnerable: 2)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {next_turn, _} = Combat.step(combat, :end_turn)
      assert State.zones!(next_turn.state, "p").retained == ["copy"]
      # Enemy Block resets before its empty turn; restore an ordinary Block gain
      # to isolate absorption across the later player's hit group.
      {state, _} =
        Resolver.resolve(next_turn.state, Effect.gain_block("e", Quantity.literal(:block, 1)))

      ready = %{next_turn | state: state}

      {done, trace} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(ready)),
          {:play, Action.play_card("copy", "e")}
        )

      hits = Enum.filter(trace, &(&1.op == :hit))
      assert length(hits) == count
      assert Enum.map(hits, & &1.base_amount) == List.duplicate(1, count)
      assert Enum.map(hits, & &1.amount) == List.duplicate(3, count)
      assert Enum.sum(Enum.map(hits, & &1.block_consumed)) == 1
      assert State.actor!(done.state, "e").hp == 41 - 3 * count
      assert State.actor!(done.state, "e").vulnerable == 1
      assert State.actor!(done.state, "p").weak == 1
      assert State.zones!(done.state, "p").retained == []
      assert State.zones!(done.state, "p").discard == ["copy"]
      assert TurnStats.get(done.state, "p").attacks_played == 1
      assert TurnStats.get(done.state, "p").hits_dealt == count

      assert Combat.preview(ready, {:play, Action.play_card("copy", "e")}) == %{
               observation: Combat.observe(done),
               trace: trace
             }
    end
  end

  test "a freshly drawn Retain trait adds to Sands of Time, then Flying Sleeves uses its own hit count" do
    for {card, count} <- [{FlyingSleeves.base(), 2}, {FlyingSleeves.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{"sands" => "BGSandsOfTime", "sleeves" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["sands", "sleeves"]))

      {state, trace} = CardPlay.play(state, catalog, "p", Action.play_card("sands", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 5
      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("sleeves", "e"))
      assert Enum.count(trace, &(&1.op == :hit)) == count
      assert State.actor!(done, "e").hp == 95 - count
      assert State.actor!(done, "p").energy == 0
    end
  end
end
