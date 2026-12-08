defmodule Spire.SpotWeaknessTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, Die, Program, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SpotWeakness
  @fixtures __DIR__ |> Path.join("fixtures/spot_weakness.json") |> File.read!() |> :json.decode()

  test "84 actual Python plays compare every face, absent roll, cap, payment and cleanup" do
    assert length(@fixtures["cases"]) == 84

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(SpotWeakness.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 1, strength: example["strength"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      die =
        if example["face"] == 0,
          do: %Die{},
          else: %Die{initial: example["face"], face: example["face"], locked: true}

      initial = %{initial | die: die}
      action = Action.play_card(example["key"])
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").strength == example["after"]["strength"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.zones!(done, "p").exhaust == []
      assert done.rng.state == example["after"]["rng_state"]
      assert done.die == die

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for {card, maximum} <- [{SpotWeakness.base(), 3}, {SpotWeakness.upgraded(), 4}] do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)

      assert Program.mechanics(card.body).condition.arguments
             |> List.last()
             |> Map.fetch!(:arguments)
             |> List.last() == %{
               op: :literal,
               unit: :die_face,
               value: maximum
             }
    end
  end

  test "the current modified face decides the gain and the new Strength affects both later hits" do
    for {card, maximum} <- [{SpotWeakness.base(), 3}, {SpotWeakness.upgraded(), 4}],
        {original, face} <- [{4, 3}, {3, 4}, {6, 5}] do
      catalog = Catalog.new(Cards.definitions(), %{"spot" => card.key, "twin" => "BGTwin Strike"})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 2, strength: 2),
            "e" => Actor.new(:enemy, 40, 40, block: 2)
          },
          42
        )
        |> State.put_zones("p", Zones.new(hand: ["spot", "twin"]))

      state = %{state | die: %Die{initial: original, face: face, locked: true}}
      {ready, _} = CardPlay.play(state, catalog, "p", Action.play_card("spot"))
      strength = if face <= maximum, do: 3, else: 2
      assert State.actor!(ready, "p").strength == strength
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("twin", "e"))

      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [
               1 + strength,
               1 + strength
             ]

      assert State.actor!(done, "e").hp == 40 - 2 * strength
      assert State.actor!(done, "p").energy == 0
      assert done.rng == state.rng
      assert done.die == state.die
    end
  end
end
