defmodule Spire.DrawExhaustTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  @fixtures __DIR__ |> Path.join("fixtures/draw_exhaust.json") |> File.read!() |> :json.decode()

  defp state(draw, known \\ []) do
    State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
    |> State.put_zones("p", Zones.new(hand: ["held"], draw: draw, known_top: known))
  end

  test "20 actual source batches preserve top-first Exhaust order, existing copies and RNG" do
    assert length(@fixtures["cases"]) == 20

    for ex <- @fixtures["cases"] do
      keys = ex["draw"] ++ ex["previous"] ++ ["held"]
      card = Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      catalog = Catalog.new([card], Map.new(keys, &{&1, card.key}))
      initial = state(ex["draw"], Enum.reverse(ex["draw"]))
      initial = %{initial | rng: Spire.RNG.new(ex["seed"])}

      initial =
        State.put_zones(initial, "p", %{State.zones!(initial, "p") | exhaust: ex["previous"]})

      rule =
        Program.transfer_all(Target.relative(:self), :draw, :exhaust)
        |> Program.bind_targets(%{self: "p"})

      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
      {done, trace} = Program.run(initial, rule, catalog: catalog)
      expected = ex["after"]
      assert State.zones!(done, "p").exhaust == expected["exhaust"]
      assert State.zones!(done, "p").draw == expected["draw"]
      assert State.zones!(done, "p").hand == expected["hand"]
      assert State.zones!(done, "p").known_top == []
      assert done.rng.state == expected["rng_state"]
      assert TurnStats.get(done, "p").cards_exhausted == length(ex["draw"])

      assert Program.preview(initial, rule, catalog: catalog) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "all copies move before one event window, and hidden preview reveals no card identity" do
    empty =
      Condition.compare(:eq, Quantity.resource("p", :draw_count), Quantity.literal(:count, 0))

    rule = Program.transfer_all("p", :draw, :exhaust)

    initial =
      state(["secret-a", "secret-b"])
      |> Reactions.register(
        "watch",
        Trigger.new(
          :card_exhausted,
          Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          condition: empty
        )
      )

    preview = Program.preview(initial, rule)
    assert preview.status == :requires_chance
    assert preview.trace == []
    assert preview.blocked_effect.unknown_source
    assert preview.observation == State.observe(initial)
    refute inspect(preview) =~ "secret-a"
    {waiting, _} = Program.run(initial, rule)
    assert length(Reactions.available(waiting)) == 2
    assert State.zones!(waiting, "p").draw == []

    done =
      Enum.reduce(Reactions.available(waiting), waiting, fn id, state ->
        elem(Reactions.resolve(state, id), 0)
      end)

    assert State.actor!(done, "p").energy == 2
    assert Program.preview(state([]), rule).trace == []
  end

  test "physical Daze returns to supply while still recording Exhaust" do
    card = Cards.Dazed.base()
    catalog = Catalog.new([card], %{"daze" => card.key})

    {done, _} =
      Program.run(state(["daze"]), Program.transfer_all("p", :draw, :exhaust), catalog: catalog)

    assert State.zones!(done, "p").exhaust == []
    assert State.zones!(done, "p").supply == ["daze"]
    assert TurnStats.get(done, "p").cards_exhausted == 1
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "real Sentinel callbacks survive a worker round trip after the whole pile is exhausted" do
    card = Cards.Sentinel.base()
    held = Card.new("held", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([card, held], %{"first" => card.key, "second" => card.key, "held" => held.key})

    initial =
      state(["first", "second"])
      |> Spire.CardAbilities.sync(catalog, "p")

    {waiting, _} =
      Program.run(initial, Program.transfer_all("p", :draw, :exhaust), catalog: catalog)

    assert State.zones!(waiting, "p").exhaust == ["second", "first"]
    assert length(Reactions.available(waiting)) == 2

    done =
      Enum.reduce(Reactions.available(waiting), waiting, fn id, state ->
        elem(
          Reactions.resolve(Codec.decode_state(Codec.encode_state(state)), id, catalog: catalog),
          0
        )
      end)

    assert State.actor!(done, "p").energy == 4
    assert TurnStats.get(done, "p").cards_exhausted == 2
  end
end
