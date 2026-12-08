defmodule Spire.AfterImageCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.AfterImage

  @fixtures __DIR__
            |> Path.join("fixtures/after_image_card.json")
            |> File.read!()
            |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "12 Python card sequences agree on costs, physical Power count, stacks and action-scoped Block" do
    for example <- @fixtures["cases"] do
      copies = Enum.map(1..example["copies"], &("power-" <> Integer.to_string(&1)))

      catalog =
        Catalog.new(
          AfterImage.definitions() ++ [idle()],
          Map.new(copies, &{&1, example["key"]}) |> Map.merge(%{"a" => "idle", "b" => "idle"})
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: copies ++ ["a", "b"]))

      played =
        Enum.reduce(copies, initial, fn copy, s ->
          {next, trace} = CardPlay.play(s, catalog, "p", Action.play_card(copy))

          assert CardPlay.preview(s, catalog, "p", Action.play_card(copy)) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          assert next.reactions.pending == []
          next
        end)

      assert State.actor!(played, "p").block == example["before_block"]
      assert State.actor!(played, "p").energy == example["energy"]
      assert State.zones!(played, "p").powers == copies
      assert length(copies) == example["power_count"]
      assert played.powers["p"]["BoardGame:BGAfterImagePower"].stacks == example["stacks"]

      choice =
        ChooseCards.new(
          "p",
          :hand,
          Quantity.literal(:count, 0),
          Quantity.literal(:count, 2),
          CardMove.new("p", CardRef.relative(:chosen), :hand, :discard, :manual_discard),
          timing: :simultaneous
        )

      {waiting, _} = Program.run(played, choice, catalog: catalog)
      {queued, _} = Choices.resolve(waiting, example["selected"])

      next =
        case Reactions.available(queued) do
          [] ->
            queued

          [id] ->
            {next, _} = Reactions.resolve(queued, id)
            next
        end

      assert State.actor!(next, "p").block == example["block"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
    end

    for c <- AfterImage.definitions() do
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "two played After Images trigger once for Prepared+'s two-card discard" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "base" => "BGAfterImage",
        "up" => "BGAfterImage+",
        "prepared" => "BGPrepared+",
        "old-a" => "idle",
        "old-b" => "idle",
        "draw-a" => "idle",
        "draw-b" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(hand: ["base", "up", "prepared", "old-a", "old-b"], draw: ["draw-a", "draw-b"])
      )

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("up"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("prepared"))
    {queued, _} = Choices.resolve(waiting, ["old-a", "old-b"])
    assert TurnStats.get(queued, "p").manual_discards == 2
    assert TurnStats.get(queued, "p").discard_actions == 1
    assert State.actor!(queued, "p").block == 0
    assert State.zones!(queued, "p").discard == ["old-a", "old-b", "prepared"]
    [id] = Reactions.available(queued)
    {next, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
    assert State.actor!(next, "p").block == 2
    assert State.zones!(next, "p").powers == ["base", "up"]
  end
end
