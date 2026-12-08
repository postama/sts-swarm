defmodule Spire.RagnarokTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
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
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "192 actual source paths verify base/upgrade transitions and choices after every printed hit" do
    assert Spire.SelectedHitFixture.verify(Cards.Ragnarok.definitions(), "ragnarok") == 192

    for card <- Cards.Ragnarok.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "Envenom waits for all five hits, status cleanup and physical-card cleanup" do
    catalog = Catalog.new(Cards.Ragnarok.definitions(), %{"c" => "BGRagnarok"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3, strength: 2, weak: 2),
        "a" => Actor.new(:enemy, 100, 100, vulnerable: 2),
        "b" => Actor.new(:enemy, 100, 100)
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

    done =
      Enum.reduce(["b", "a", "b", "a"], waiting, fn target, current ->
        assert State.zones!(current, "p").playing == ["c"]
        assert State.actor!(current, "p").weak == 2
        assert State.actor!(current, "a").vulnerable == 2
        assert Spire.Poison.count(current, "a") == 0
        assert Spire.Poison.count(current, "b") == 0

        elem(
          Choices.resolve(Codec.decode_state(Codec.encode_state(current)), target, combat: true),
          0
        )
      end)

    assert State.actor!(done, "a").hp == 91
    assert State.actor!(done, "b").hp == 96
    assert State.actor!(done, "p").weak == 1
    assert State.actor!(done, "a").vulnerable == 1
    assert State.zones!(done, "p").discard == ["c"]
    assert length(done.reactions.pending) == 5
    assert TurnStats.get(done, "p").attacks_played == 1
    assert TurnStats.get(done, "p").hits_dealt == 5
  end

  test "selected Attack hits emit one aggregate HP-damage reaction per damaged target" do
    catalog = Catalog.new(Cards.Ragnarok.definitions(), %{"c" => "BGRagnarok"})

    trigger =
      Spire.Trigger.new(
        :attack_hp_damage_dealt,
        Spire.Effect.gain_block("p", Quantity.as(:block, Quantity.event_amount(:hp))),
        actor: "p"
      )

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "a" => Actor.new(:enemy, 100, 100, block: 1),
        "b" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))
      |> Reactions.register("damage", trigger)

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("c", "a"))

    done =
      Enum.reduce(["b", "a", "b", "a"], waiting, fn target, current ->
        assert current.reactions.pending == []
        checkpoint = Codec.decode_state(Codec.encode_state(current))
        {next, _} = Choices.resolve(checkpoint, target, combat: true)
        next
      end)

    assert State.actor!(done, "a").hp < 100
    assert State.actor!(done, "b").hp < 100
    assert [%{batch: batch}, %{batch: batch}] = done.reactions.pending

    resolved =
      Enum.reduce(Reactions.available(done), done, fn id, state ->
        {next, _} = Reactions.resolve(state, id)
        next
      end)

    assert State.actor!(resolved, "p").block ==
             200 - State.actor!(done, "a").hp - State.actor!(done, "b").hp
  end

  test "full combat can exchange an upgraded partial Attack and removes defeated targets from later choices" do
    catalog = Catalog.new(Cards.Ragnarok.definitions(), %{"c" => "BGRagnarok+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "a" => Actor.new(:enemy, 1, 10),
        "b" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    enemy_rules = %{"a" => Program.sequence([]), "b" => Program.sequence([])}
    combat = Combat.new(state, catalog, "p", ["a", "b"], enemy_rules, phase: :play, turn: 1)
    {waiting, _} = Combat.step(combat, {:play, Action.play_card("c", "a")})
    assert State.actor!(waiting.state, "a").hp == 0

    done =
      Enum.reduce(1..5, waiting, fn _, current ->
        assert Combat.legal_actions(current) == [{:choose_enemy, "b"}]

        {next, trace} =
          Combat.step(Codec.decode_combat(Codec.encode_combat(current)), {:choose_enemy, "b"})

        expected = %{observation: Combat.observe(next), trace: trace}

        expected =
          if next.state.pending_choice,
            do: Map.put(expected, :status, :requires_choice),
            else: expected

        assert Combat.preview(current, {:choose_enemy, "b"}) == expected

        next
      end)

    assert done.phase == :play
    assert State.actor!(done.state, "b").hp == 95
    assert State.zones!(done.state, "p").discard == ["c"]
    assert TurnStats.get(done.state, "p").hits_dealt == 6
  end
end
