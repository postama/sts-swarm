defmodule Spire.SpiritShieldTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardFilter,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SpiritShield
  @fixtures __DIR__ |> Path.join("fixtures/spirit_shield.json") |> File.read!() |> :json.decode()
  defp idle(key, kind),
    do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

  test "48 Python plays verify all hand kinds, separate grants, cap correction and Exhaust removal" do
    assert length(@fixtures["cases"]) == 48

    for example <- @fixtures["cases"] do
      held =
        Enum.map(example["held"], fn entry ->
          idle(
            entry["copy"],
            Enum.find(CardFilter.kinds(), &(Atom.to_string(&1) == entry["kind"]))
          )
        end)

      catalog =
        Catalog.new(
          SpiritShield.definitions() ++ held,
          Map.new(held, &{&1.key, &1.key}) |> Map.put(example["key"], example["key"])
        )

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 2, block: example["block"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [example["key"] | Enum.map(held, & &1.key)]))

      action = Action.play_card(example["key"])
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").block == example["after"]["block"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.zones!(done, "p").exhaust == example["after"]["exhaust"]
      assert done.rng.state == example["after"]["rng_state"]
      gains = Enum.filter(trace, &(&1.op == :gain_block))
      assert length(gains) == length(held)
      assert Enum.all?(gains, &(&1.amount == 1))

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done

      watched =
        Reactions.register(
          initial,
          "watch",
          Trigger.new(
            :block_gained,
            Effect.gain_energy("p", Quantity.literal(:energy, 1)),
            actor: "p"
          )
        )

      {queued, _} = CardPlay.play(watched, catalog, "p", action)
      assert length(queued.reactions.pending) == min(length(held), 20 - example["block"])
    end

    for card <- SpiritShield.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "cleanup-triggered draws do not increase the captured hand count and later Body Slam uses actual Block" do
    for {card, exhausts} <- [{SpiritShield.base(), true}, {SpiritShield.upgraded(), false}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle("idle", :skill)], %{
          "dark" => "BGDark Embrace",
          "feel" => "BGFeel No Pain",
          "shield" => card.key,
          "slam" => "BGBody Slam+",
          "held" => "idle",
          "drawn" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 5),
          "e" => Actor.new(:enemy, 50, 50)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["dark", "feel", "shield", "slam", "held"],
            draw: ["drawn"],
            known_top: ["drawn"]
          )
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("shield"))
      assert State.actor!(queued, "p").block == 2
      assert Enum.count(trace, &(&1.op == :gain_block)) == 2
      assert State.zones!(queued, "p").hand == ["slam", "held"]
      assert length(Reactions.available(queued)) == if(exhausts, do: 2, else: 0)

      ready =
        Enum.reduce(
          Reactions.available(queued),
          Codec.decode_state(Codec.encode_state(queued)),
          fn id, current ->
            {next, _} = Reactions.resolve(current, id, catalog: catalog)
            next
          end
        )

      expected = if exhausts, do: 3, else: 2

      assert State.zones!(ready, "p").hand ==
               if(exhausts, do: ["slam", "held", "drawn"], else: ["slam", "held"])

      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("slam", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == expected
      assert State.actor!(done, "e").hp == 50 - expected
      assert State.actor!(done, "p").block == expected
      assert State.actor!(done, "p").energy == 0
    end
  end
end
