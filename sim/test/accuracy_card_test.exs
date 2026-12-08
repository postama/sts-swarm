defmodule Spire.AccuracyCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Power,
    Program,
    Quantity,
    Shivs,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Accuracy

  test "16 Python plays verify costs and physical Power placement; the upgrade is free" do
    assert Spire.CatalogFixture.verify(Accuracy, "accuracy_card") == 16
    assert Cards.fetch!("BGAccuracy") == Accuracy.base()
    assert Cards.fetch!("BGAccuracy+") == Card.upgraded(Accuracy.base())
    assert Accuracy.upgraded().upgrade == nil

    for card <- Accuracy.definitions() do
      catalog = Catalog.new(Accuracy.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy")

      if card.key == "BGAccuracy" do
        refute action in CardPlay.legal_actions(initial, catalog, "p")
        assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
      else
        assert action in CardPlay.legal_actions(initial, catalog, "p")
      end

      initial = State.put_actor(initial, "p", Actor.new(:player, 10, 10, energy: 1))
      {done, _} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").energy == if(card.key == "BGAccuracy", do: 0, else: 1)
      assert done.powers["p"]["BGAccuracy"].stacks == 1
      assert State.zones!(done, "p").powers == ["copy"]
      assert Power.hit_bonus(done, "p", :shiv_token) == 1
      assert Power.hit_bonus(done, "p") == 0
    end
  end

  test "two physical Powers stack for tokens while an ordinary multi-hit keeps ordinary damage" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGAccuracy",
        "up" => "BGAccuracy+",
        "attack" => "BGFlyingSleeves"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6, strength: 2),
        "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
      })
      |> State.put_stance("p", :wrath)
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "attack"]))
      |> Shivs.put("p", 2)

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("base"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("up"))
    assert state.powers["p"]["BGAccuracy"].stacks == 2
    assert State.zones!(state, "p").powers == ["base", "up"]
    {state, trace} = Program.run(state, Shivs.use("p", "e"))
    assert Enum.find(trace, &(&1.op == :hit)).amount == 12
    assert State.actor!(state, "e").vulnerable == 0

    {done, trace} =
      CardPlay.play(
        Codec.decode_state(Codec.encode_state(state)),
        catalog,
        "p",
        Action.play_card("attack", "e")
      )

    assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [4, 4]
    assert State.actor!(done, "e").hp == 80
    assert State.actor!(done, "p").strength == 2
    assert Shivs.count(done, "p") == 1
    assert TurnStats.get(done, "p").cards_played == 3
    assert TurnStats.get(done, "p").attacks_played == 2

    assert CardPlay.preview(state, catalog, "p", Action.play_card("attack", "e")) == %{
             observation: State.observe(done),
             trace: trace
           }
  end

  test "Accuracy's physical copy and bonus persist across turns" do
    catalog = Catalog.new(Accuracy.definitions(), %{"copy" => "BGAccuracy"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["copy"]))

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    {combat, _} = Combat.step(combat, {:play, Action.play_card("copy")})
    {combat, _} = Combat.step(combat, :end_turn)
    assert combat.turn == 2
    assert State.zones!(combat.state, "p").powers == ["copy"]
    {state, _} = Program.run(combat.state, Shivs.gain("p", Quantity.literal(:count, 1)))
    before = %{combat | state: state}
    {done, trace} = Combat.step(before, {:use_shiv, "e"})
    assert State.actor!(done.state, "e").hp == 98

    assert Combat.preview(before, {:use_shiv, "e"}) == %{
             observation: Combat.observe(done),
             trace: trace
           }

    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end
end
