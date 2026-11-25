defmodule Spire.ConfusionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.{DefendRed, Whirlwind}
  alias Spire.Content.BoardGame.Powers.Confusion

  test "the first fixed-cost card pays the replacement and clears the whole Power" do
    {state, catalog} = confused_player(4)
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("defend"))

    assert State.actor!(state, "p").energy == 2
    assert PowerChange.sources(state, "p") == []

    assert CardPlay.legal_actions(state, catalog, "p") ==
             for(x <- 0..2, do: Action.play_card("whirlwind", nil, x))
  end

  test "the replacement fixes X for both legality and damage through worker exchange" do
    {state, catalog} = confused_player(3)
    state = state |> Codec.encode_state() |> Codec.decode_state()

    assert CardPlay.legal_actions(state, catalog, "p") == [
             Action.play_card("defend"),
             Action.play_card("whirlwind", nil, 2)
           ]

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("whirlwind", nil, 2))
    {done, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.actor!(done, "p").energy == 1
    assert State.actor!(done, "e").hp == 8
    assert Action.play_card("defend") in CardPlay.legal_actions(done, catalog, "p")

    {short, catalog} = confused_player(1)
    assert CardPlay.legal_actions(short, catalog, "p") == []
  end

  defp confused_player(energy) do
    defend = DefendRed.base()
    whirlwind = Whirlwind.base()

    catalog =
      Catalog.new([defend, whirlwind], %{"defend" => defend.key, "whirlwind" => whirlwind.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: energy),
        "e" => Actor.new(:enemy, 10, 10)
      })
      |> State.put_zones("p", Zones.new(hand: ["defend", "whirlwind"]))

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "p", Confusion.definition(), Quantity.literal(:count, 2))
      )

    {state, catalog}
  end
end
