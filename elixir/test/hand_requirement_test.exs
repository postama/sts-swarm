defmodule Spire.HandRequirementTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardFilter,
    CardMove,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Zones
  }

  defp state(hand),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: hand))

  defp required(playable \\ true),
    do:
      Card.new(
        "required",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.gain_energy("p", Quantity.literal(:energy, 2)),
        play_condition:
          Spire.Condition.compare(
            :eq,
            Quantity.card_count(
              Spire.Target.relative(:self),
              :hand,
              CardFilter.negate(CardFilter.kind(:attack))
            ),
            Quantity.conditional(
              Spire.Condition.card_in(
                Spire.Target.relative(:self),
                Spire.CardRef.relative(:source),
                :hand
              ),
              Quantity.literal(:count, 1),
              Quantity.literal(:count, 0)
            )
          ),
        playable: playable
      )

  test "requirements use other physical hand copies and update after visible movement" do
    attack = Card.new("skill-name", Quantity.literal(:energy, 0), :attack, Program.sequence([]))

    catalog =
      Catalog.new([required(), attack], %{
        "self" => "required",
        "same-definition" => "required",
        "attack" => "skill-name"
      })

    initial = state(["self", "same-definition", "attack"])
    action = Action.play_card("self")
    refute action in CardPlay.legal_actions(initial, catalog, "p")
    assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
    {ready, _} = Program.run(initial, CardMove.new("p", "same-definition", :hand, :discard))
    assert action in CardPlay.legal_actions(ready, catalog, "p")
    {next, trace} = CardPlay.play(ready, catalog, "p", action)
    assert State.actor!(next, "p").energy == 2

    assert CardPlay.preview(ready, catalog, "p", action) == %{
             observation: State.observe(next),
             trace: trace
           }
  end

  test "each kind is checked by trait and a static unplayable flag still wins" do
    for kind <- [:attack, :skill, :power, :status, :curse], playable <- [true, false] do
      other = Card.new("attack-name", Quantity.literal(:energy, 0), kind, Program.sequence([]))

      catalog =
        Catalog.new([required(playable), other], %{"copy" => "required", "other" => "attack-name"})

      assert Action.play_card("copy") in CardPlay.legal_actions(
               state(["copy", "other"]),
               catalog,
               "p"
             ) ==
               (playable and kind == :attack)
    end

    catalog = Catalog.new([required()], %{"copy" => "required"})
    assert Action.play_card("copy") in CardPlay.legal_actions(state(["copy"]), catalog, "p")
  end

  test "general play conditions inspect the actual pre-play state without removing the source" do
    condition =
      Spire.Condition.all([
        Spire.Condition.card_in(
          Spire.Target.relative(:self),
          Spire.CardRef.relative(:source),
          :hand
        ),
        Spire.Condition.compare(
          :eq,
          Quantity.card_count(Spire.Target.relative(:self), :hand, CardFilter.all([])),
          Quantity.literal(:count, 1)
        )
      ])

    card = %{required() | play_condition: condition}
    catalog = Catalog.new([card], %{"self" => card.key})
    initial = state(["self"])
    assert CardPlay.legal_actions(initial, catalog, "p") == [Action.play_card("self")]
    {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("self"))
    assert State.zones!(done, "p").hand == []
  end

  test "the model and strict card exchange preserve the requirement independently of names" do
    card = required()
    assert Card.mechanics(card).play_condition == Spire.Condition.mechanics(card.play_condition)
    assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    assert Codec.decode_card(Codec.encode_card(card)) == card
    json = Codec.encode_card(card) |> :json.decode()
    bad = update_in(json, ["payload"], &Map.delete(&1, "play_condition"))

    assert_raise ArgumentError, fn ->
      Codec.decode_card(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end
end
