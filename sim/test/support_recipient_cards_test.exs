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

  test "Sentinel's chosen Block recipient does not receive its caster-owned Exhaust Energy" do
    for {card, block, energy} <- [
          {Cards.Sentinel.base(), 2, 2},
          {Cards.Sentinel.upgraded(), 3, 3}
        ] do
      {state, catalog} = initial(card)
      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical"))
      assert Choices.available(waiting) == ["p", "q"]

      {played, _} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "q", combat: true)

      assert State.actor!(played, "q").block == block + 2
      assert State.actor!(played, "p").block == 0

      {exhausted, _} =
        Spire.CardMove.resolve(played, Spire.CardMove.new("p", "physical", :discard, :exhaust),
          catalog: catalog
        )

      [id] = Spire.Reactions.available(exhausted)
      {done, _} = Spire.Reactions.resolve(Codec.decode_state(Codec.encode_state(exhausted)), id)
      assert State.actor!(done, "p").energy == 2 + energy
      assert State.actor!(done, "q").energy == 0
    end
  end

  test "Vigilance grants another player's Block before changing only its caster's stance" do
    for {card, block} <- [{Cards.Vigilance.base(), 2}, {Cards.Vigilance.upgraded(), 3}] do
      {state, catalog} = initial(card)
      state = State.put_stance(state, "p", :wrath)
      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical"))
      assert State.stance!(waiting, "p") == :wrath

      {done, _} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "q", combat: true)

      assert State.actor!(done, "q").block == block + 2
      assert State.actor!(done, "p").block == 0
      assert State.stance!(done, "p") == :calm
      assert State.stance!(done, "q") == :neutral
      assert State.actor!(done, "p").energy == 1
    end
  end

  test "Swivel base remains self-only and its upgrade shares Block without sharing the free Attack" do
    key = Powers.FreeAttack.definition().key

    for {card, upgraded} <- [{Cards.Swivel.base(), false}, {Cards.Swivel.upgraded(), true}] do
      {state, catalog} = initial(card)
      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical"))

      done =
        if upgraded do
          assert Choices.available(waiting) == ["p", "q"]
          refute Map.has_key?(waiting.powers["p"], key)

          {result, _} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "q", combat: true)

          assert State.actor!(result, "q").block == 5
          assert State.actor!(result, "p").block == 0
          result
        else
          assert waiting.pending_choice == nil
          assert State.actor!(waiting, "p").block == 4
          assert State.actor!(waiting, "q").block == 0
          waiting
        end

      assert done.powers["p"][key].stacks == 1
      refute Map.has_key?(done.powers["q"], key)
      assert State.actor!(done, "p").energy == 1
    end
  end

  test "shared Block triggers only the recipient's Juggernaut, whose target choice stays with them" do
    card = Cards.Sentinel.base()
    {state, catalog} = initial(card)

    state =
      Enum.reduce([{"p", 5}, {"q", 2}], state, fn {owner, stacks}, current ->
        {next, _} =
          PowerChange.resolve(
            current,
            PowerChange.new(
              :apply_power,
              owner,
              Powers.Juggernaut.definition(),
              Quantity.literal(:count, stacks)
            )
          )

        next
      end)

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical"))
    {played, _} = Choices.resolve(waiting, "q", combat: true)
    assert State.zones!(played, "p").discard == ["physical"]
    [id] = Spire.Reactions.available(played)
    {choosing, _} = Spire.Reactions.resolve(Codec.decode_state(Codec.encode_state(played)), id)
    assert choosing.pending_choice.spec.owner == "q"

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(choosing)), "e", combat: true)

    assert State.actor!(done, "e").hp == 98
    assert Spire.Reactions.available(done) == []
    assert TurnStats.get(done, "p").cards_played == 1
    assert TurnStats.get(done, "q").cards_played == 0
  end
end
