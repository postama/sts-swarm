defmodule Spire.RetentionChoiceFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  def verify(power, name) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      cards =
        Enum.map(example["hand"], fn key ->
          Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]),
            retain: key == "innate",
            ethereal: key == "ethereal"
          )
        end)

      catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

      state =
        State.new(
          %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)},
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(hand: example["hand"], retain_grants: example["forced"])
        )
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})
        |> Reactions.register(
          "stop-at-enemy",
          Trigger.new(:enemy_turn_start, Program.sequence([]))
        )

      {state, _} =
        PowerChange.resolve(
          state,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, example["stacks"]))
        )

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {ending, _} = Combat.step(combat, :end_turn)
      waiting = to_choice_or_boundary(ending)

      if example["candidates"] == [] do
        assert waiting.state.pending_choice == nil
      else
        assert waiting.state.pending_choice.candidates == example["candidates"]
        assert Choices.available(waiting.state) == Enum.map(example["results"], & &1["selected"])
      end

      for expected <- example["results"] do
        done =
          if waiting.state.pending_choice do
            action = {:choose_cards, expected["selected"]}
            {next, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), action)
            preview = Combat.preview(waiting, action)
            assert preview.observation == Combat.observe(next)
            assert preview.trace == trace
            to_choice_or_boundary(next)
          else
            waiting
          end

        assert Enum.any?(done.state.reactions.pending, &(&1.trigger == "stop-at-enemy"))
        zones = State.zones!(done.state, "p")
        assert zones.hand == expected["hand"]
        assert zones.discard == expected["discard"]
        assert zones.exhaust == expected["exhaust"]
        assert zones.retained == expected["retained"]
        assert zones.retain_grants == []
        assert done.state.rng.state == expected["rng_state"]
        assert Codec.decode_combat(Codec.encode_combat(done)) == done
      end
    end

    length(cases)
  end

  defp to_choice_or_boundary(combat) do
    cond do
      combat.state.pending_choice != nil ->
        combat

      Enum.any?(combat.state.reactions.pending, &(&1.trigger == "stop-at-enemy")) ->
        combat

      true ->
        [action | _] = Combat.legal_actions(combat)
        {next, _} = Combat.step(combat, action)
        to_choice_or_boundary(next)
    end
  end
end
