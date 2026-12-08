defmodule Spire.SignatureMoveTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SignatureMove

  test "128 Python scenarios verify no-other-Attacks, all other card kinds, costs and hits" do
    assert Spire.HandAttackFixture.verify(SignatureMove, "signature_move") == 128
  end

  test "playing Clash removes the other Attack and enables Signature Move without an identity exception" do
    for {key, hp} <- [{"BGSignatureMove", 11}, {"BGSignatureMove+", 9}] do
      catalog = Catalog.new(Cards.definitions(), %{"signature" => key, "clash" => "BGClash"})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["signature", "clash"]))

      refute Action.play_card("signature", "e") in CardPlay.legal_actions(initial, catalog, "p")
      assert Action.play_card("clash", "e") in CardPlay.legal_actions(initial, catalog, "p")
      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("clash", "e"))
      assert State.actor!(ready, "p").energy == 2
      assert Action.play_card("signature", "e") in CardPlay.legal_actions(ready, catalog, "p")
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("signature", "e"))
      assert State.actor!(done, "e").hp == hp
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").discard == ["clash", "signature"]

      assert CardPlay.preview(ready, catalog, "p", Action.play_card("signature", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end
end
