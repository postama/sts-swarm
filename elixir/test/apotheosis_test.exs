defmodule Spire.ApotheosisTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual source card costs/application and Power effects through shared fixtures" do
    assert Spire.CatalogFixture.verify(Cards.Apotheosis, "apotheosis_card") == 16

    assert Spire.ScopedCardBonusFixture.verify(Powers.Apotheosis.definition(), "apotheosis_power") ==
             640

    assert Powers.fetch!("BGApotheosisPower") == Powers.Apotheosis.definition()
    for card <- Cards.Apotheosis.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "both variants improve base and upgraded starter cards across the non-Defect characters" do
    for card <- Cards.Apotheosis.definitions(),
        {strike_module, defend_module} <- [
          {Cards.StrikeRed, Cards.DefendRed},
          {Cards.StrikeGreen, Cards.DefendGreen},
          {Cards.StrikeWatcher, Cards.DefendWatcher}
        ],
        upgraded <- [false, true] do
      strike = if upgraded, do: strike_module.upgraded(), else: strike_module.base()
      defend = if upgraded, do: defend_module.upgraded(), else: defend_module.base()

      catalog =
        Catalog.new(Cards.definitions(), %{
          "power" => card.key,
          "strike" => strike.key,
          "defend" => defend.key
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["power", "strike", "defend"]))

      {powered, _} = CardPlay.play(initial, catalog, "p", Action.play_card("power"))
      {defended, _} = CardPlay.play(powered, catalog, "p", Action.play_card("defend"))
      {done, _} = CardPlay.play(defended, catalog, "p", Action.play_card("strike", "e"))
      assert State.actor!(done, "p").block == if(upgraded, do: 3, else: 2)
      assert State.actor!(done, "e").hp == if(upgraded, do: 97, else: 98)
      assert State.zones!(done, "p").powers == ["power"]
      assert State.zones!(done, "p").exhaust == []
      assert done.powers["p"]["BGApotheosisPower"].stacks == 1
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "physical sources stack, but a different Strike only receives its printed damage" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "a" => "BGApotheosis",
        "b" => "BGApotheosis+",
        "strike" => "BGStrike_R",
        "other" => "BGPommel Strike"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "b", "strike", "other"], draw_blocked: true))

    state =
      Enum.reduce(["a", "b", "strike", "other"], state, fn copy, current ->
        target = if copy in ["strike", "other"], do: "e", else: nil
        elem(CardPlay.play(current, catalog, "p", Action.play_card(copy, target)), 0)
      end)

    assert State.actor!(state, "e").hp == 95
    assert state.powers["p"]["BGApotheosisPower"].stacks == 2
    assert State.zones!(state, "p").powers == ["a", "b"]
  end
end
