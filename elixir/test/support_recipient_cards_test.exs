defmodule Spire.SupportRecipientCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Power,
    PowerChange,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp apply_bonus(state, owner, amount) do
    power =
      Power.new("block-bonus", [], card_block_bonus: Quantity.as(:block, Quantity.power(:stacks)))

    {next, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, amount))
      )

    next
  end

  defp initial(card) do
    catalog = Catalog.new([card], %{"physical" => card.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["physical"]))
      |> State.put_zones("q", Zones.new())
      |> apply_bonus("p", 2)
      |> apply_bonus("q", 4)

    {state, catalog}
  end

  test "six support definitions grant their caster's modified Block to self or another living player" do
    cases = [
      {Cards.GhostlyArmor.base(), 2, 1},
      {Cards.GhostlyArmor.upgraded(), 3, 1},
      {Cards.Protect.base(), 3, 2},
      {Cards.Protect.upgraded(), 4, 2},
      {Cards.GoodInstincts.base(), 1, 0},
      {Cards.GoodInstincts.upgraded(), 2, 0}
    ]

    for {card, block, cost} <- cases, target <- ["p", "q"] do
      {state, catalog} = initial(card)
      action = Action.play_card("physical")
      {waiting, trace} = CardPlay.play(state, catalog, "p", action)
      assert Choices.available(waiting) == ["p", "q"]
      assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
      assert State.actor!(waiting, "p").energy == 3 - cost
      assert State.zones!(waiting, "p").playing == ["physical"]

      {done, selected_trace} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

      assert State.actor!(done, target).block == block + 2
      other = if target == "p", do: "q", else: "p"
      assert State.actor!(done, other).block == 0
      assert State.zones!(done, "p").discard == ["physical"]
      assert State.zones!(done, "q").hand == []
      assert TurnStats.get(done, "p").cards_played == 1
      assert TurnStats.get(done, "q").cards_played == 0

      assert Choices.preview(waiting, target, combat: true) == %{
               observation: State.observe(done),
               trace: selected_trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "Burst copy and original choose support recipients independently" do
    card = Cards.GoodInstincts.base()
    {state, catalog} = initial(card)

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Burst.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {copy, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical"))
    assert Choices.available(copy) == ["p", "q"]

    {original, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(copy)), "q", combat: true)

    assert State.actor!(original, "q").block == 3
    assert State.actor!(original, "p").block == 0
    assert Choices.available(original) == ["p", "q"]

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(original)), "p", combat: true)

    assert State.actor!(done, "p").block == 3
    assert State.actor!(done, "q").block == 3
    assert TurnStats.get(done, "p").cards_played == 2
    assert State.zones!(done, "p").discard == ["physical"]
    assert done.card_copies == %{}
  end
end
