defmodule Spire.CarveRealityTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "72 actual Python scenarios verify every primary and optional different-enemy outcome" do
    assert Spire.OptionalOtherFixture.verify(Cards.CarveReality.definitions(), "carve_reality") ==
             72

    for card <- Cards.CarveReality.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "both hits finish before deferred Envenom and use one Attack's status cleanup" do
    catalog = Catalog.new(Cards.CarveReality.definitions(), %{"c" => "BGCarveReality"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2, weak: 2),
        "a" => Actor.new(:enemy, 100, 100, vulnerable: 2),
        "b" => Actor.new(:enemy, 100, 100, vulnerable: 2)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Envenom.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("c", "a"))
    assert Reactions.available(waiting) == []
    assert Choices.available(waiting) == [[], ["b"]]

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["b"], combat: true)

    assert State.actor!(done, "a").hp == 97
    assert State.actor!(done, "b").hp == 97
    assert State.actor!(done, "a").vulnerable == 1
    assert State.actor!(done, "b").vulnerable == 1
    assert State.actor!(done, "p").weak == 1
    assert Enum.count(trace, &(&1.op == :remove_weak)) == 1
    assert State.zones!(done, "p").discard == ["c"]
    assert length(done.reactions.pending) == 2
    assert Enum.sort(Enum.map(done.reactions.pending, & &1.body.target)) == ["a", "b"]
  end

  test "the first defeat does not consume Weak before the second enemy's hit" do
    catalog = Catalog.new(Cards.CarveReality.definitions(), %{"c" => "BGCarveReality"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2, weak: 2),
        "a" => Actor.new(:enemy, 3, 100, vulnerable: 1),
        "b" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("c", "a"))
    {done, _} = Choices.resolve(waiting, ["b"], combat: true)
    assert State.actor!(done, "a").hp == 0
    assert State.actor!(done, "b").hp == 98
    assert State.actor!(done, "p").weak == 1
    assert State.outcome(done) == :ongoing
  end

  test "full combat exposes serializable optional actions and decline resolves only the primary hit" do
    catalog = Catalog.new(Cards.CarveReality.definitions(), %{"c" => "BGCarveReality+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "a" => Actor.new(:enemy, 100, 100),
        "b" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    enemy_rules = %{"a" => Program.sequence([]), "b" => Program.sequence([])}

    combat =
      Combat.new(
        state,
        catalog,
        "p",
        ["a", "b"],
        enemy_rules,
        phase: :play,
        turn: 1
      )

    {waiting, _} = Combat.step(combat, {:play, Action.play_card("c", "a")})
    assert Combat.legal_actions(waiting) == [{:choose_enemy, []}, {:choose_enemy, ["b"]}]
    action = Codec.decode_combat_action(Codec.encode_combat_action({:choose_enemy, []}))
    {done, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), action)
    assert State.actor!(done.state, "a").hp == 96
    assert State.actor!(done.state, "b").hp == 100
    assert Combat.preview(waiting, action) == %{observation: Combat.observe(done), trace: trace}
  end
end
