defmodule Spire.NirvanaTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Scry,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  @fixtures __DIR__ |> Path.join("fixtures/nirvana_scry.json") |> File.read!() |> :json.decode()

  test "actual card costs and 288 Scry cases cover every discard subset and Block cap" do
    assert Spire.CatalogFixture.verify(Cards.Nirvana, "nirvana_card") == 16
    assert length(@fixtures["cases"]) == 288

    for example <- @fixtures["cases"] do
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      copies = Map.new(example["draw"] ++ ["held", "old"], &{&1, "idle"})
      catalog = Catalog.new([idle], copies)

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, block: example["block"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["held"],
            draw: example["draw"],
            discard: ["old"],
            known_top: Enum.reverse(example["draw"]),
            draw_blocked: example["blocked"]
          )
        )

      {initial, _} =
        Program.run(
          initial,
          PowerChange.new(
            :apply_power,
            "p",
            Powers.Nirvana.definition(),
            Quantity.literal(:count, example["stacks"])
          )
        )

      rule = Scry.new("p", Quantity.literal(:count, example["count"]))
      {waiting, trace} = Program.run(initial, rule, catalog: catalog)
      assert Program.preview(initial, rule, catalog: catalog) == Choices.result(waiting, trace)
      assert State.actor!(waiting, "p").block == example["block"]

      if example["results"] == [] do
        assert waiting.pending_choice == nil
        assert Reactions.available(waiting) == []
        assert State.actor!(waiting, "p").block == example["waiting"]["block"]
      end

      for result <- example["results"] do
        {ready, _} = Choices.resolve(waiting, result["selected"], combat: true)
        [id] = Reactions.available(ready)
        {done, _} = Reactions.resolve(ready, id, catalog: catalog, combat: true)
        expected = result["after"]
        zones = State.zones!(done, "p")

        assert {zones.draw, zones.discard, zones.hand} ==
                 {expected["draw"], expected["discard"], expected["hand"]}

        assert State.actor!(done, "p").block == expected["block"]
        assert zones.draw_blocked == example["blocked"]
        assert done.rng.state == expected["rng_state"]
        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end

    assert Powers.fetch!("NirvanaPower") == Powers.Nirvana.definition()
    for card <- Cards.Nirvana.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "physical copies combine and their ability Block is not increased by Dexterity" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGNirvana",
        "up" => "BGNirvana+",
        "eye" => "BGThirdEye",
        "draw" => "BGStrike_R"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(hand: ["base", "up", "eye"], draw: ["draw"], known_top: ["draw"])
      )

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Dexterity.definition(),
          Quantity.literal(:count, 2)
        )
      )

    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {ready, _} = CardPlay.play(one, catalog, "p", Action.play_card("up"))
    {waiting, _} = CardPlay.play(ready, catalog, "p", Action.play_card("eye"))
    assert State.actor!(waiting, "p").block == 4
    assert State.zones!(waiting, "p").playing == ["eye"]
    {printed_done, _} = Choices.resolve(waiting, [], combat: true)
    assert State.zones!(printed_done, "p").discard == ["eye"]
    [id] = Reactions.available(printed_done)
    {done, _} = Reactions.resolve(printed_done, id, catalog: catalog, combat: true)
    assert State.actor!(done, "p").block == 7
    assert State.zones!(done, "p").powers == ["base", "up"]
  end
end
