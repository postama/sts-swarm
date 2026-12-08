defmodule Spire.SelectedHitFixture do
  @moduledoc false
  import ExUnit.Assertions
  alias Spire.{Action, Actor, CardPlay, Catalog, Choices, Codec, State, TurnStats, Zones}

  def verify(definitions, name) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      key = example["key"]

      actors =
        Map.new(0..2, fn i ->
          {"e#{i}",
           Actor.new(:enemy, example["hp"], 40,
             block: Enum.at([0, 3, 1], i),
             vulnerable: Enum.at([1, 0, 2], i)
           )}
        end)
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: 3,
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      initial =
        State.new(actors, example["seed"])
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [key]))

      catalog = Catalog.new(definitions, %{key => key})
      action = Action.play_card(key, "e#{example["first_target"]}")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      assert CardPlay.preview(initial, catalog, "p", action) == Choices.result(waiting, trace)
      check(waiting, example["initial"], key)

      Enum.reduce(example["steps"], waiting, fn step, current ->
        target = "e#{step["target"]}"
        assert Codec.decode_state(Codec.encode_state(current)) == current

        {next, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(current)), target, combat: true)

        assert Choices.preview(current, target, combat: true) == Choices.result(next, trace)
        check(next, step["after"], key)
        next
      end)
    end

    length(cases)
  end

  defp check(state, expected, key) do
    for {enemy, i} <- Enum.with_index(expected["enemies"]) do
      actual = State.actor!(state, "e#{i}")

      assert {actual.hp, actual.block, actual.vulnerable} ==
               {enemy["hp"], enemy["block"], enemy["vulnerable"]}
    end

    assert State.actor!(state, "p").weak == expected["weak"]
    assert State.actor!(state, "p").energy == expected["energy"]
    assert State.zones!(state, "p").hand == expected["hand"]
    assert State.zones!(state, "p").discard == expected["discard"]
    assert Choices.available(state) == Enum.map(expected["targets"], &"e#{&1}")
    assert State.zones!(state, "p").playing == if(expected["targets"] == [], do: [], else: [key])

    assert TurnStats.get(state, "p").attacks_played ==
             if(expected["targets"] == [], do: 1, else: 0)

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end
end
