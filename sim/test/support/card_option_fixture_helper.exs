defmodule Spire.CardOptionFixture do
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
    Program,
    Quantity,
    State,
    Zones
  }

  defp compare(state, expected) do
    player = State.actor!(state, "p")

    assert {player.hp, player.block, player.strength, player.weak, player.energy, player.miracles} ==
             {expected["hp"], expected["block"], expected["strength"], expected["weak"],
              expected["energy"], expected["miracles"]}

    for {enemy, i} <- Enum.with_index(expected["enemies"]) do
      actual = State.actor!(state, "e#{i}")

      assert {actual.hp, actual.block, actual.weak, actual.vulnerable} ==
               {enemy["hp"], enemy["block"], enemy["weak"], enemy["vulnerable"]}
    end

    zones = State.zones!(state, "p")

    assert {zones.hand, zones.draw, zones.discard, zones.exhaust, zones.powers, zones.playing} ==
             {expected["hand"], expected["draw"], expected["discard"], expected["exhaust"],
              expected["powers"], []}

    assert state.rng.state == expected["rng_state"]
  end

  def verify(module, name) do
    fixture =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for ex <- fixture["cases"] do
      card = Enum.find(module.definitions(), &(&1.key == ex["key"]))

      catalog =
        Catalog.new(module.definitions() ++ [idle], %{card.key => card.key, "idle" => "idle"})

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: ex["energy"],
              miracles: ex["miracles"],
              block: ex["block"],
              strength: ex["strength"],
              weak: ex["weak"]
            ),
          "e0" =>
            Actor.new(:enemy, 100, 100, block: ex["enemy_block"], vulnerable: ex["vulnerable"]),
          "e1" =>
            Actor.new(:enemy, 100, 100, block: ex["enemy_block"], vulnerable: ex["vulnerable"])
        })
        |> State.put_zones("p", Zones.new(hand: [card.key, "idle"]))

      plays =
        Enum.map(
          ex["plays"],
          &Action.play_card(
            card.key,
            if(&1["target"] == :null, do: nil, else: "e#{&1["target"]}")
          )
        )

      assert Enum.filter(CardPlay.legal_actions(initial, catalog, "p"), &(&1.copy == card.key)) ==
               plays

      for {action, play} <- Enum.zip(plays, ex["plays"]) do
        {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
        assert CardPlay.preview(initial, catalog, "p", action) == Choices.result(waiting, trace)

        if play["options"] == [] do
          compare(waiting, play["after"])
        else
          assert Choices.available(waiting) == play["options"]
          assert State.zones!(waiting, "p").playing == [card.key]
          assert State.zones!(waiting, "p").exhaust == []

          for result <- play["outcomes"] do
            {done, trace} =
              Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), result["option"],
                combat: true
              )

            compare(done, result["after"])

            assert Choices.preview(waiting, result["option"], combat: true) == %{
                     observation: State.observe(done),
                     trace: trace
                   }

            assert Codec.decode_state(Codec.encode_state(done)) == done
          end
        end
      end

      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end

    length(fixture["cases"])
  end
end
