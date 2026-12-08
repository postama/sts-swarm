defmodule Spire.CorpseExplosionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Poison,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp build(hand, draw \\ [], hp \\ 20) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "corpse" => "BGCorpseExplosion",
        "up" => "BGCorpseExplosion+",
        "burst" => "BGBurst+",
        "omni" => "BGOmniscience"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, hp, hp),
        "other" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new(hand: hand, draw: draw))

    {state, catalog}
  end

  defp choose(state, selection),
    do: Choices.resolve(Codec.decode_state(Codec.encode_state(state)), selection, combat: true)

  test "an escaping target releases the attachment with no explosion or defeat reaction" do
    {state, catalog} = build(["corpse", "up"])
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("corpse", "e"))
    {escaped, trace} = Spire.EnemyEscape.resolve(state, Spire.EnemyEscape.new("e", "p"))

    assert State.outcome(escaped) == :ongoing
    assert State.actor!(escaped, "other").hp == 20
    assert escaped.reactions.pending == []
    assert escaped.card_attachments == %{}
    assert State.zones!(escaped, "p").discard == ["corpse"]
    assert Enum.any?(trace, &match?(%{op: :attachment_released}, &1))

    {attached, _} = CardPlay.play(escaped, catalog, "p", Action.play_card("up", "other"))
    assert attached.card_attachments["up"].target == "other"
  end

  test "128 actual named source scenarios verify Poison, costs, row damage, discard and definition registration" do
    assert Spire.AttachmentFixture.verify("corpse_explosion", Cards.CorpseExplosion) == 128

    assert Powers.fetch!("BoardGame:BGCorpseExplosionPower") ==
             Powers.CorpseExplosion.definition()

    for card <- Cards.CorpseExplosion.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "Burst permits separate Poison targets while the one physical attachment stays on the copy's target" do
    {state, catalog} = build(["burst", "corpse"])
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("burst"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("corpse", "e"))
    {done, _} = choose(waiting, "other")
    assert Poison.count(done, "e") == 2
    assert Poison.count(done, "other") == 2
    assert State.zones!(done, "p").attached == ["corpse"]
    assert done.card_attachments["corpse"].target == "other"
    assert done.card_attachments["corpse"].damage == 6
    assert State.zones!(done, "p").discard == ["burst"]
    assert done.card_copies == %{}
    assert TurnStats.get(done, "p").cards_played == 3
  end

  test "Poison defeat resolves the attached non-Attack damage once and returns the physical card to discard" do
    {state, catalog} = build(["corpse"], [], 2)
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("corpse", "e"))
    {waiting, _} = Program.run(state, Poison.proc(), catalog: catalog, combat: true)
    assert State.actor!(waiting, "e").hp == 0
    assert State.zones!(waiting, "p").attached == ["corpse"]
    [id] = Reactions.available(waiting)

    {done, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(waiting)), id,
        catalog: catalog,
        combat: true
      )

    assert State.actor!(done, "other").hp == 14
    assert done.card_attachments == %{}
    assert State.zones!(done, "p").discard == ["corpse"]
    assert TurnStats.get(done, "p").attacks_played == 0
    assert TurnStats.get(done, "p").cards_exhausted == 0
    assert Poison.remaining(done) == 30
    assert Reactions.available(done) == []
  end

  test "actual Omniscience keeps Corpse Explosion attached instead of Exhausting its physical card" do
    {state, catalog} = build(["omni"], ["corpse"])
    {searching, _} = CardPlay.play(state, catalog, "p", Action.play_card("omni"))
    {original_target, _} = choose(searching, ["corpse"])
    {copy_target, _} = choose(original_target, "e")
    {done, _} = choose(copy_target, "e")
    assert Poison.count(done, "e") == 4
    assert State.zones!(done, "p").attached == ["corpse"]
    assert State.zones!(done, "p").exhaust == ["omni"]
    assert State.actor!(done, "p").energy == 3
    assert map_size(done.card_attachments) == 1
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "Sadistic Nature can defeat the copy's target before the original without attaching a second time" do
    {state, catalog} = build(["burst", "corpse"], [], 2)

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Sadistic.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("burst"))
    {targeting, _} = CardPlay.play(state, catalog, "p", Action.play_card("corpse", "e"))
    {first, _} = choose(targeting, "e")
    [id] = Reactions.available(first)
    {defeated, _} = Reactions.resolve(first, id, catalog: catalog, combat: true)
    assert State.actor!(defeated, "e").hp == 0
    [id] = Reactions.available(defeated)

    {resumed, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(defeated)), id,
        catalog: catalog,
        combat: true
      )

    assert resumed.card_attachments == %{}
    assert State.zones!(resumed, "p").discard == ["burst", "corpse"]
    assert Poison.count(resumed, "other") == 2
    [id] = Reactions.available(resumed)
    {done, _} = Reactions.resolve(resumed, id, catalog: catalog, combat: true)
    assert State.actor!(done, "other").hp == 12
    assert done.card_attachments == %{}
    assert Reactions.available(done) == []
  end
end
