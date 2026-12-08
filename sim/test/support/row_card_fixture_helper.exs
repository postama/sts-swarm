defmodule Spire.RowCardFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  def verify(module, name) do
    document =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    idle = Card.new("hidden", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- document["cases"] do
      c = Enum.find(module.definitions(), &(&1.key == example["key"]))

      catalog =
        Catalog.new(module.definitions() ++ [idle], %{c.key => c.key, "hidden" => "hidden"})

      actors =
        Map.new(
          0..3,
          &{"e#{&1}",
           Actor.new(:enemy, 100, 100, block: example["block"], vulnerable: example["vulnerable"])}
        )
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: example["energy"],
            block: Map.get(example, "player_block", 0),
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      initial =
        State.new(actors, example["seed"])
        |> Spire.CombatStats.put_round("p", Map.get(example, "turn", 1))
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> State.put_zones(
          "p",
          Zones.new(hand: [c.key], draw: List.duplicate("hidden", example["draw_size"]))
        )
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      action = Action.play_card(c.key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      if example["played"] do
        {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
        assert CardPlay.preview(initial, catalog, "p", action) == Choices.result(waiting, trace)
        assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")

        for choice <- example["choices"] do
          target = "e#{choice["target"]}"

          {done, trace} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

          expected = choice["after"]

          for {enemy, i} <- Enum.with_index(expected["enemies"]) do
            actual = State.actor!(done, "e#{i}")

            assert {actual.hp, actual.block, actual.weak, actual.vulnerable} ==
                     {enemy["hp"], enemy["block"], enemy["weak"], enemy["vulnerable"]}
          end

          assert State.actor!(done, "p").energy == expected["energy"]
          assert State.actor!(done, "p").block == Map.get(expected, "player_block", 0)
          assert State.actor!(done, "p").weak == expected["weak"]
          assert State.zones!(done, "p").hand == expected["hand"]
          assert State.zones!(done, "p").discard == expected["discard"]
          assert State.zones!(done, "p").exhaust == expected["exhaust"]
          assert State.zones!(done, "p").draw == List.duplicate("hidden", example["draw_size"])
          assert TurnStats.get(done, "p").attacks_played == if(c.kind == :attack, do: 1, else: 0)
          assert TurnStats.get(done, "p").cards_played == 1
          assert done.rng.state == expected["rng_state"]

          assert Choices.preview(waiting, target, combat: true) == %{
                   observation: State.observe(done),
                   trace: trace
                 }

          assert Codec.decode_state(Codec.encode_state(done)) == done
        end
      else
        assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
      end

      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "unfamiliar"}) == Card.mechanics(c)
    end

    length(document["cases"])
  end
end
