defmodule Spire.DrawDiscardPairFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Actor,
    Card,
    CardAbilities,
    Catalog,
    Choices,
    Codec,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  def verify(power, filename) do
    fixtures =
      __DIR__
      |> Path.join("../fixtures/" <> filename <> ".json")
      |> File.read!()
      |> :json.decode()

    for example <- fixtures["cases"] do
      before = example["before"]
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

      copies =
        Map.new(
          before["hand"] ++ before["draw"],
          &{&1, if(&1 == "BGReflex", do: "BGReflex", else: "idle")}
        )

      catalog = Catalog.new([idle] ++ Cards.Reflex.definitions(), copies)

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, block: before["block"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: before["hand"],
            draw: before["draw"],
            known_top: Enum.reverse(before["draw"]),
            draw_blocked: example["blocked"]
          )
        )

      {initial, _} =
        Program.run(
          initial,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, example["stacks"]))
        )

      initial =
        if example["mode"] == "reflex_after_image" do
          elem(
            Program.run(
              initial,
              PowerChange.new(
                :apply_power,
                "p",
                Powers.AfterImage.definition(),
                Quantity.literal(:count, 1)
              )
            ),
            0
          )
        else
          initial
        end

      initial = CardAbilities.sync(initial, catalog, "p")
      queued = Reactions.record(initial, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
      [id] = Reactions.available(queued)
      {first, _} = Reactions.resolve(queued, id, catalog: catalog, combat: true)
      assert_snapshot(first, example["first"])

      done =
        Enum.reduce(example["steps"], first, fn step, current ->
          assert [step["selected"]] in Choices.available(current)

          {next, _} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(current)), [step["selected"]],
              combat: true,
              catalog: catalog
            )

          next = drain(next, catalog)
          assert_snapshot(next, step["after"])
          next
        end)

      assert done.reaction_continuations == []
      assert done.pending_choice == nil
    end

    length(fixtures["cases"])
  end

  defp drain(state, catalog) do
    assert Codec.decode_state(Codec.encode_state(state)) == state

    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id, catalog: catalog, combat: true)
        drain(next, catalog)
    end
  end

  defp assert_snapshot(state, expected) do
    z = State.zones!(state, "p")

    assert {z.hand, z.draw, z.discard, z.exhaust} ==
             {expected["hand"], expected["draw"], expected["discard"], expected["exhaust"]}

    assert State.actor!(state, "p").block == expected["block"]
    assert TurnStats.get(state, "p").manual_discards == expected["manual_discards"]
    assert not is_nil(state.pending_choice) == expected["waiting"]
    assert state.rng.state == expected["rng_state"]
  end
end
