defmodule Spire.LegSweepTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Condition,
    Effect,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.LegSweep
  alias Spire.Content.BoardGame.Powers.Distraction

  test "16 Python plays compare Block, Weak, cost, discard and official Block-cap corrections" do
    assert Spire.CatalogFixture.verify(LegSweep, "leg_sweep") == 16
    assert Card.upgraded(LegSweep.base()) == LegSweep.upgraded()

    for card <- LegSweep.definitions() do
      assert Cards.fetch!(card.key) == card
      catalog = Catalog.new(LegSweep.definitions(), %{"copy" => card.key})

      for energy <- [0, 1] do
        state =
          State.new(%{
            "p" => Actor.new(:player, 10, 10, energy: energy),
            "e" => Actor.new(:enemy, 100, 100)
          })
          |> State.put_zones("p", Zones.new(hand: ["copy"]))

        assert CardPlay.legal_actions(state, catalog, "p") == []

        assert_raise ArgumentError, fn ->
          CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
        end
      end
    end
  end

  test "Block facts see the pre-Weak state and their reactions wait until card cleanup" do
    for card <- LegSweep.definitions(), block <- [19, 20], weak <- [0, 2, 3] do
      catalog = Catalog.new(LegSweep.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2, block: block),
          "a" => Actor.new(:enemy, 100, 100, weak: weak),
          "b" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "early",
          Trigger.new(:block_gained, Effect.gain_energy("p", Quantity.literal(:energy, 1)),
            condition:
              Condition.compare(:eq, Quantity.resource("a", :weak), Quantity.literal(:weak, 0)),
            max_per_turn: 1
          )
        )
        |> Reactions.register(
          "late",
          Trigger.new(:block_gained, Effect.gain_energy("p", Quantity.literal(:energy, 5)),
            condition:
              Condition.compare(:eq, Quantity.resource("a", :weak), Quantity.literal(:weak, 1)),
            max_per_turn: 1
          )
        )

      {state, _} =
        Program.run(
          state,
          PowerChange.new(
            :apply_power,
            "p",
            Distraction.definition(),
            Quantity.literal(:count, 2)
          )
        )

      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "a"))
      assert State.actor!(queued, "p").block == 20
      assert State.actor!(queued, "p").energy == 0
      assert State.actor!(queued, "a").weak == min(3, weak + 1)
      assert State.actor!(queued, "b").weak == 0
      assert State.zones!(queued, "p").discard == ["copy"]

      assert Enum.find_index(trace, &(&1.op == :gain_block)) <
               Enum.find_index(trace, &(&1.op == :apply_weak))

      refute Enum.any?(queued.reactions.pending, &(&1.trigger == "late"))
      early = block == 19 and weak == 0
      assert Enum.any?(queued.reactions.pending, &(&1.trigger == "early")) == early

      done =
        Enum.reduce(queued.reactions.pending, queued, fn _, current ->
          [id | _] = Reactions.available(current)
          {next, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(current)), id)
          next
        end)

      assert State.actor!(done, "p").energy == if(early, do: 1, else: 0)
      assert State.actor!(done, "p").block == 20
    end
  end
end
