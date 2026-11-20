defmodule Spire.SandsOfTimeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardFilter,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SandsOfTime
  @fixtures __DIR__ |> Path.join("fixtures/sands_of_time.json") |> File.read!() |> :json.decode()

  test "192 Python plays distinguish Retain traits from last-turn memory and compare modified hits" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      held =
        Enum.map(example["held"], fn entry ->
          kind = Enum.find(CardFilter.kinds(), &(Atom.to_string(&1) == entry["kind"]))

          Card.new(entry["copy"], Quantity.literal(:energy, 0), kind, Program.sequence([]),
            retain: entry["retain"]
          )
        end)

      catalog =
        Catalog.new(
          SandsOfTime.definitions() ++ held,
          Map.new(held, &{&1.key, &1.key}) |> Map.put(example["key"], example["key"])
        )

      hand = [example["key"] | Enum.map(held, & &1.key)]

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
          Zones.new(hand: hand, retained: if(example["memory"], do: hand, else: []))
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
      zones = State.zones!(done, "p")
      assert zones.hand == example["after"]["hand"]
      assert zones.discard == example["after"]["discard"]
      assert zones.retained == example["after"]["retained"]
      assert done.rng.state == example["after"]["rng_state"]
      multiplier = if example["key"] == "BGSandsOfTime", do: 2, else: 3
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 3 + example["count"] * multiplier

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- SandsOfTime.definitions() do
      assert card.retain
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Warcry moves one Retain trait out while a freshly redrawn Sands copy still adds to the next hit" do
    for {card, multiplier} <- [{SandsOfTime.base(), 2}, {SandsOfTime.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "first" => card.key,
          "second" => card.key,
          "wind" => "BGWindmillStrike",
          "warcry" => "BGWarcry"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 4),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["first", "second", "wind", "warcry"]))

      {first, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("first", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 3 + 2 * multiplier
      {waiting, _} = CardPlay.play(first, catalog, "p", Action.play_card("warcry"))
      assert State.zones!(waiting, "p").hand == ["second", "wind", "first"]
      assert State.zones!(waiting, "p").retained == []
      {ready, _} = Choices.resolve(waiting, ["wind"])
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("second", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 3 + multiplier
      assert State.actor!(done, "e").hp == 94 - 3 * multiplier
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").hand == ["first"]
      assert State.zones!(done, "p").known_top == ["wind"]
    end
  end

  test "actually Retaining the only copy does not make it count itself" do
    for card <- SandsOfTime.definitions() do
      catalog = Catalog.new(SandsOfTime.definitions(), %{"copy" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {next_turn, _} = Combat.step(combat, :end_turn)
      assert State.zones!(next_turn.state, "p").retained == ["copy"]
      {done, trace} = Combat.step(next_turn, {:play, Action.play_card("copy", "e")})
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 3
      assert State.actor!(done.state, "e").hp == 97
    end
  end
end
