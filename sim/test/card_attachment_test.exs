defmodule Spire.CardAttachmentTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardAttachment,
    CardPlay,
    CardRef,
    Catalog,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Zones
  }

  defp card(key \\ "probe", damage \\ 6) do
    own = Target.relative(:self)

    body =
      CardAttachment.new(
        own,
        CardRef.relative(:source),
        Target.relative(:target),
        Spire.AttachmentFixture.power(),
        Quantity.literal(:damage, damage)
      )

    Card.new(key, Quantity.literal(:energy, 0), :skill, body, target: :enemy)
  end

  defp initial(hand, hp \\ 20) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10),
      "e" => Actor.new(:enemy, hp, hp),
      "other" => Actor.new(:enemy, 20, 20)
    })
    |> State.put_zones("p", Zones.new(hand: hand))
  end

  test "128 actual source attachment and death scenarios cover row/Boss scope, modifiers and cleanup" do
    assert Spire.AttachmentFixture.verify("card_attachments") == 128
  end

  test "copied text reserves the one physical original and cannot create a second attachment" do
    card = card()
    catalog = Catalog.new([card], %{"physical" => card.key})
    rule = Autoplay.new("p", "physical", :hand, target: "e", copies: 1)
    {waiting, _} = Program.run(initial(["physical"]), rule, catalog: catalog)
    assert Choices.available(waiting) == ["e", "other"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "other")
    assert State.zones!(done, "p").attached == ["physical"]
    assert map_size(done.card_attachments) == 1
    assert done.card_attachments["physical"].target == "other"
    assert done.card_copies == %{}

    assert Enum.any?(done.reactions.triggers, fn {id, _} ->
             String.starts_with?(id, "@attachment/")
           end)

    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "a second physical probe with the same ability cannot replace the existing combat-wide marker" do
    first = card()
    second = card("second", 10)
    catalog = Catalog.new([first, second], %{"one" => first.key, "two" => second.key})

    {state, _} =
      CardPlay.play(initial(["one", "two"]), catalog, "p", Action.play_card("one", "e"))

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("two", "other"))
    assert done.card_attachments["one"].damage == 6
    refute Map.has_key?(done.card_attachments, "two")
    assert State.zones!(done, "p").discard == ["two"]
  end

  test "Omniscience-style forced Exhaust leaves the physical card attached, per user clarification" do
    card = card()
    catalog = Catalog.new([card], %{"physical" => card.key})

    rule =
      Autoplay.new("p", "physical", :hand, target: "e", copies: 1, cleanup: :exhaust_after_play)

    {waiting, _} = Program.run(initial(["physical"]), rule, catalog: catalog)
    {done, _} = Choices.resolve(waiting, "e")
    assert State.zones!(done, "p").attached == ["physical"]
    assert State.zones!(done, "p").exhaust == []
  end

  test "a final enemy defeat releases the physical card without needing a post-victory action" do
    card = card()
    catalog = Catalog.new([card], %{"physical" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 1, 1)})
      |> State.put_zones("p", Zones.new(hand: ["physical"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical", "e"))
    {done, _} = Program.run(state, Effect.lose_hp("e", Quantity.literal(:hp, 1)), combat: true)
    assert State.outcome(done) == :won
    assert State.zones!(done, "p").discard == ["physical"]
    assert done.card_attachments == %{}
    assert Reactions.available(done) == []
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "defeat between a copy and original releases once and keeps the original available to finish" do
    base = card()

    body =
      Program.sequence([
        base.body,
        Effect.lose_hp(Target.relative(:target), Quantity.literal(:hp, 1))
      ])

    card = %{base | body: body}
    catalog = Catalog.new([card], %{"physical" => card.key})
    rule = Autoplay.new("p", "physical", :hand, target: "e", copies: 1)
    {targeting, _} = Program.run(initial(["physical"], 1), rule, catalog: catalog, combat: true)
    {waiting, _} = Choices.resolve(targeting, "e", combat: true)
    assert State.zones!(waiting, "p").playing == ["physical"]
    [id] = Reactions.available(waiting)

    {done, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(waiting)), id,
        catalog: catalog,
        combat: true
      )

    assert State.actor!(done, "other").hp == 13
    assert State.zones!(done, "p").discard == ["physical"]
    assert done.card_attachments == %{}
    assert done.card_play_snapshots == %{}
    assert Reactions.available(done) == []
  end

  test "worker exchange rejects a physical attachment without the matching derived ability" do
    card = card()
    catalog = Catalog.new([card], %{"physical" => card.key})

    {state, _} =
      CardPlay.play(initial(["physical"]), catalog, "p", Action.play_card("physical", "e"))

    tampered = %{state | reactions: %{state.reactions | triggers: %{}}}
    assert_raise ArgumentError, fn -> Codec.decode_state(Codec.encode_state(tampered)) end

    assert_raise ArgumentError, fn ->
      CardAttachment.validate_state!(%{state | next_card_attachment: 1})
    end
  end
end
