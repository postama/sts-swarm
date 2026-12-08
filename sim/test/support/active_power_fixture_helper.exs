defmodule Spire.ActivePowerFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    ActivePower,
    Actor,
    Choices,
    Codec,
    EnemyLayout,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  def verify(definition, name) do
    fixtures =
      __DIR__
      |> Path.join("../fixtures/" <> name <> "_active_power.json")
      |> File.read!()
      |> :json.decode()

    for example <- fixtures["cases"] do
      actors =
        Map.new(0..3, &{"e#{&1}", Actor.new(:enemy, 100, 100)})
        |> Map.put(
          "e0",
          Actor.new(:enemy, 100, 100, block: example["block"], vulnerable: example["vulnerable"])
        )
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: 2,
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      initial =
        State.new(actors, example["seed"])
        |> State.put_zones("p", Zones.new())
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      {initial, _} =
        Program.run(
          initial,
          PowerChange.new(
            :apply_power,
            "p",
            definition,
            Quantity.literal(:count, example["stacks"])
          )
        )

      {waiting, _} =
        if example["fallback"] do
          queued =
            Reactions.record(initial, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

          [id] = Reactions.available(queued)
          Reactions.resolve(queued, id, combat: true)
        else
          {next, trace} = ActivePower.activate(initial, "p", definition.key, combat: true)

          assert ActivePower.preview_transition(initial, "p", definition.key, combat: true) ==
                   {next, trace}

          {next, trace}
        end

      assert_snapshot(waiting, example["waiting"], definition)
      expected_targets = Enum.map(example["targets"], &"e#{&1}")
      assert Choices.available(waiting) == expected_targets
      assert ActivePower.remaining(waiting, "p", definition.key) == 0

      for choice <- example["choices"] do
        {done, _} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e#{choice["target"]}",
            combat: true
          )

        assert_snapshot(done, choice["after"], definition)
        assert ActivePower.available(done, "p") == []
        assert done.pending_choice == nil
        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end

    length(fixtures["cases"])
  end

  defp assert_snapshot(state, expected, definition) do
    for {field, key} <- [{:hp, "hp"}, {:block, "block"}, {:vulnerable, "vulnerable"}] do
      assert Enum.map(0..3, &Map.fetch!(State.actor!(state, "e#{&1}"), field)) == expected[key]
    end

    assert State.actor!(state, "p").hp == expected["player_hp"]
    assert State.actor!(state, "p").weak == expected["weak"]
    assert State.actor!(state, "p").energy == expected["energy"]

    assert Map.get(state.reactions.turn_uses, PowerChange.active_id("p", definition.key), 0) ==
             expected["used"]

    assert state.rng.state == expected["rng_state"]
  end
end
