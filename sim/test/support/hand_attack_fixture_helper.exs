defmodule Spire.HandAttackFixture do
  @moduledoc false
  import ExUnit.Assertions
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, Program, Quantity, State, Zones}

  @kinds %{
    "attack" => :attack,
    "skill" => :skill,
    "power" => :power,
    "status" => :status,
    "curse" => :curse
  }
  def verify(module, name) do
    fixture =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for example <- fixture["cases"] do
      held =
        Enum.map(example["held"], fn record ->
          Card.new(
            record["copy"],
            Quantity.literal(:energy, 0),
            Map.fetch!(@kinds, record["kind"]),
            Program.sequence([]),
            contains_strike: Map.get(record, "strike", false)
          )
        end)

      catalog =
        Catalog.new(
          module.definitions() ++ held,
          Map.new(held, &{&1.key, &1.key}) |> Map.put("copy", example["key"])
        )

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: example["energy"],
              strength: example["strength"],
              weak: example["weak"]
            ),
          "e" =>
            Actor.new(:enemy, 40, 40, block: example["block"], vulnerable: example["vulnerable"])
        })
        |> State.put_zones("p", Zones.new(hand: ["copy" | Enum.map(held, & &1.key)]))

      action = Action.play_card("copy", "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      next =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          assert_raise ArgumentError, fn -> CardPlay.preview(initial, catalog, "p", action) end
          initial
        end

      result = example["after"]

      assert {State.actor!(next, "e").hp, State.actor!(next, "e").block,
              State.actor!(next, "e").vulnerable} ==
               {result["hp"], result["block"], result["vulnerable"]}

      assert {State.actor!(next, "p").energy, State.actor!(next, "p").weak} ==
               {result["energy"], result["weak"]}

      assert State.zones!(next, "p").hand == result["hand"]
      assert State.zones!(next, "p").discard == result["discard"]
      assert Codec.decode_state(Codec.encode_state(next)) == next
    end

    for c <- module.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end

    length(fixture["cases"])
  end
end
