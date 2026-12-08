defmodule Spire.DrawCallbackTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardMove,
    CardRef,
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
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/mandatory_draw_callbacks.json")
            |> File.read!()
            |> :json.decode()

  defp callback(payment) do
    own = Target.relative(:self)

    Program.conditional(
      Condition.compare(
        :gte,
        Quantity.resource(own, :energy),
        Quantity.literal(:energy, payment)
      ),
      Program.sequence([
        Effect.spend_energy(own, Quantity.literal(:energy, payment)),
        CardMove.new(own, CardRef.relative(:source), :hand, :exhaust)
      ])
    )
  end

  defp catalog(payment) do
    status =
      Card.new("status", Quantity.literal(:energy, 0), :status, Program.sequence([]),
        exhaust_destination: :supply,
        on_draw: callback(payment)
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    Catalog.new([status, idle], %{
      "s0" => "status",
      "s1" => "status",
      "s2" => "status",
      "idle" => "idle"
    })
  end

  defp state(energy, seed, blocked \\ false) do
    State.new(
      %{"p" => Actor.new(:player, 10, 10, energy: energy), "e" => Actor.new(:enemy, 100, 100)},
      seed
    )
    |> State.put_zones(
      "p",
      Zones.new(
        draw: ["s1", "idle", "s0"],
        discard: ["s2"],
        known_top: ["s0", "idle", "s1"],
        draw_blocked: blocked
      )
    )
  end

  test "96 actual Python transitions cover immediate payment, repeated draws, locks, and reshuffles" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      catalog = catalog(example["payment"])
      initial = state(example["energy"], example["seed"], example["blocked"])
      rule = Effect.draw("p", Quantity.literal(:count, example["count"]))
      {next, [result]} = Program.run(initial, rule, catalog: catalog)
      expected = example["after"]
      zones = State.zones!(next, "p")

      for field <- [:hand, :draw, :discard, :exhaust, :supply],
          do: assert(Map.fetch!(zones, field) == expected[Atom.to_string(field)])

      assert State.actor!(next, "p").energy == expected["energy"]
      assert result.cards == expected["drawn"]
      assert result.drawn == length(expected["drawn"])
      assert next.rng.state == expected["rng_state"]
      assert next.pending_choice == nil
      assert Codec.decode_state(Codec.encode_state(next)) == next
      assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
      preview = Program.preview(initial, rule, catalog: catalog)

      if example["count"] <= 3 or example["blocked"],
        do: assert(preview == %{observation: State.observe(next), trace: [result]}),
        else: assert(preview.status == :requires_chance)
    end
  end

  test "mandatory work completes before the drawn event and the hidden-prefix chance boundary" do
    catalog = catalog(1)

    trigger =
      Trigger.new(:card_drawn, Effect.gain_block("p", Quantity.literal(:block, 1)),
        actor: "p",
        card: "s0",
        condition:
          Condition.compare(:eq, Quantity.resource("p", :energy), Quantity.literal(:energy, 0))
      )

    initial = state(1, 42) |> Reactions.register("after-payment", trigger)
    initial = State.put_zones(initial, "p", %{State.zones!(initial, "p") | known_top: ["s0"]})

    preview =
      Program.preview(initial, Effect.draw("p", Quantity.literal(:count, 2)), catalog: catalog)

    assert preview.status == :requires_chance
    assert preview.observation.actors["p"].energy == 0
    assert preview.observation.zones["p"].supply == ["s0"]
    assert preview.observation.zones["p"].hand == []

    {next, _} =
      Program.run(initial, Effect.draw("p", Quantity.literal(:count, 1)), catalog: catalog)

    assert length(Reactions.available(next)) == 1
    [id] = Reactions.available(next)
    {done, _} = Reactions.resolve(next, id, catalog: catalog)
    assert State.actor!(done, "p").block == 1
  end

  test "a terminal mandatory callback stops later draws and preview needs no hidden outcome" do
    card =
      Card.new("lethal", Quantity.literal(:energy, 0), :status, Program.sequence([]),
        on_draw: Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 10))
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([card, idle], %{
        "s0" => "lethal",
        "s1" => "idle",
        "s2" => "idle",
        "idle" => "idle"
      })

    initial = state(1, 42)
    initial = State.put_zones(initial, "p", %{State.zones!(initial, "p") | known_top: ["s0"]})
    rule = Effect.draw("p", Quantity.literal(:count, 4))
    {next, trace} = Program.run(initial, rule, catalog: catalog, combat: true)
    assert State.outcome(next) == :lost
    assert State.zones!(next, "p").hand == ["s0"]
    assert State.zones!(next, "p").draw == ["s1", "idle"]

    assert Program.preview(initial, rule, catalog: catalog, combat: true) == %{
             observation: State.observe(next),
             trace: trace
           }
  end

  test "callback definitions reject nested draws and arbitrary suspension" do
    assert_raise ArgumentError, fn ->
      Card.new("bad", Quantity.literal(:energy, 0), :status, Program.sequence([]),
        on_draw: Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
      )
    end

    assert Card.mechanics(%{catalog(1).definitions["status"] | key: "renamed"}) ==
             Card.mechanics(catalog(1).definitions["status"])
  end
end
