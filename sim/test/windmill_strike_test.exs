defmodule Spire.WindmillStrikeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Program,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.WindmillStrike

  @fixtures __DIR__
            |> Path.join("fixtures/windmill_strike.json")
            |> File.read!()
            |> :json.decode()

  test "128 Python plays compare retained bonus, modifiers, payment, cleanup and cleared memory" do
    assert length(@fixtures["cases"]) == 128

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(WindmillStrike.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: 2,
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [example["key"]],
            retained: if(example["retained"], do: [example["key"]], else: [])
          )
        )

      action = Action.play_card(example["key"], "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} == {
               example["after"]["hp"],
               example["after"]["block"],
               example["after"]["vulnerable"]
             }

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.zones!(done, "p").retained == example["after"]["retained"]
      assert done.rng.state == example["after"]["rng_state"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- WindmillStrike.definitions() do
      assert card.retain and card.contains_strike
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Warcry topdecks a fresh copy while the other copy actually Retains through the turn boundary" do
    for {card, bonus} <- [{WindmillStrike.base(), 3}, {WindmillStrike.upgraded(), 5}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "kept" => card.key,
          "fresh" => card.key,
          "warcry" => "BGWarcry"
        })

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["kept", "fresh", "warcry"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {waiting, _} = Combat.step(combat, {:play, Action.play_card("warcry")})
      assert ["fresh"] in Choices.available(waiting.state)
      {ready, _} = Combat.step(waiting, {:choose_cards, ["fresh"]})
      {next_turn, _} = Combat.step(ready, :end_turn)
      assert next_turn.phase == :play
      assert State.zones!(next_turn.state, "p").hand == ["kept", "fresh"]
      assert State.zones!(next_turn.state, "p").retained == ["kept"]

      {done, trace} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(next_turn)),
          {:play, Action.play_card("kept", "e")}
        )

      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 2 + bonus
      assert State.zones!(done.state, "p").retained == []
      assert State.zones!(done.state, "p").hand == ["fresh"]
    end
  end

  test "Retain memory belongs to one physical copy and is forgotten after leaving hand" do
    for {card, bonus} <- [{WindmillStrike.base(), 3}, {WindmillStrike.upgraded(), 5}] do
      catalog =
        Catalog.new(WindmillStrike.definitions(), %{"kept" => card.key, "fresh" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["kept", "fresh"], retained: ["kept"]))

      {first, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("kept", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 2 + bonus
      {second, trace} = CardPlay.play(first, catalog, "p", Action.play_card("fresh", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 2
      {returned, _} = CardMove.resolve(second, CardMove.new("p", "kept", :discard, :hand))
      {done, trace} = CardPlay.play(returned, catalog, "p", Action.play_card("kept", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 2
      assert State.actor!(done, "e").hp == 94 - bonus
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").retained == []
    end
  end
end
