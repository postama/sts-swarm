defmodule Spire.CardDiscountFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    CardCostGrant,
    CardPlay,
    Catalog,
    Codec,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  def verify(name, power \\ nil) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      cost =
        if example["cost"] == -1,
          do: CardCost.x(),
          else: Quantity.literal(:energy, example["cost"])

      card = Card.new("probe", cost, :skill, Program.sequence([]))
      catalog = Catalog.new([card], %{"probe" => "probe"})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10, energy: example["energy"], miracles: example["miracles"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(hand: ["probe"], retained: if(example["retained"], do: ["probe"], else: []))
        )

      ready =
        if power do
          {state, _} =
            PowerChange.resolve(
              initial,
              PowerChange.new(
                :apply_power,
                "p",
                power,
                Quantity.literal(:count, example["stacks"])
              )
            )

          state =
            Reactions.record(state, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

          [id] = Reactions.available(state)
          {next, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(state)), id)
          next
        else
          rule =
            CardCostGrant.discount_retained("p", Quantity.literal(:energy, example["stacks"]))

          {next, trace} = Program.run(initial, rule)

          assert Program.preview(initial, rule) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
          next
        end

      effective = CardCost.effective(cost, ready, "p", card, "probe")

      if example["effective_cost"] == -1,
        do: assert(match?(%CardCost{}, effective)),
        else: assert(Quantity.evaluate(effective, ready) == example["effective_cost"])

      actions = CardPlay.legal_actions(ready, catalog, "p")

      assert Enum.map(actions, &(&1.x_energy || :null)) ==
               Enum.map(example["results"], & &1["x_energy"])

      for expected <- example["results"] do
        x = if expected["x_energy"] == :null, do: nil, else: expected["x_energy"]
        action = Action.play_card("probe", nil, x)
        {done, trace} = CardPlay.play(ready, catalog, "p", action)

        assert {State.actor!(done, "p").energy, State.actor!(done, "p").miracles} ==
                 {expected["energy"], expected["miracles"]}

        assert State.zones!(done, "p").hand == expected["hand"]
        assert State.zones!(done, "p").discard == expected["discard"]
        assert State.zones!(done, "p").cost_discounts == %{}
        assert done.rng.state == expected["rng_state"]

        assert CardPlay.preview(ready, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end

    length(cases)
  end
end
