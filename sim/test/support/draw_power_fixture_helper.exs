defmodule Spire.DrawPowerFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Actor,
    Card,
    Catalog,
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

  alias Spire.Content.BoardGame.Cards

  def verify(power, filename) do
    fixtures =
      __DIR__
      |> Path.join("../fixtures/" <> filename <> ".json")
      |> File.read!()
      |> :json.decode()

    for example <- fixtures["cases"] do
      drawn = Cards.fetch!(example["drawn_key"])
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      copies = Map.new(example["draw"] ++ ["old"], &{&1, "idle"}) |> Map.put("drawn", drawn.key)
      catalog = Catalog.new([idle, drawn], copies)

      actors =
        Map.new(
          0..3,
          &{"e#{&1}",
           Actor.new(:enemy, 100, 100, block: example["block"], vulnerable: example["vulnerable"])}
        )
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
        |> State.put_zones(
          "p",
          Zones.new(
            draw: example["draw"],
            known_top: Enum.reverse(example["draw"]),
            discard: ["old"],
            draw_blocked: example["blocked"]
          )
        )
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      {initial, _} =
        Program.run(
          initial,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, example["stacks"]))
        )

      event =
        Event.new(:card_drawn, "p", Quantity.literal(:count, 1), "drawn")
        |> Event.with_card_definition(drawn)

      queued = Reactions.record(initial, event)
      assert Reactions.available(queued) != [] == example["eligible"]

      waiting =
        if example["eligible"] do
          [id] = Reactions.available(queued)
          {next, trace} = Reactions.resolve(queued, id, combat: true, catalog: catalog)
          preview = Reactions.preview(queued, id, combat: true, catalog: catalog)

          if Map.get(preview, :status) != :requires_chance,
            do: assert(preview == Choices.result(next, trace))

          next
        else
          queued
        end

      assert_snapshot(waiting, example["waiting"])
      assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")

      for choice <- example["choices"] do
        target = "e#{choice["target"]}"

        {done, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target,
            combat: true,
            catalog: catalog
          )

        assert_snapshot(done, choice["after"])

        assert Choices.preview(waiting, target, combat: true, catalog: catalog) == %{
                 observation: State.observe(done),
                 trace: trace
               }
      end

      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    end

    length(fixtures["cases"])
  end

  defp assert_snapshot(state, expected) do
    for {enemy, i} <- Enum.with_index(expected["enemies"]) do
      actual = State.actor!(state, "e#{i}")

      assert {actual.hp, actual.block, actual.weak, actual.vulnerable} ==
               {enemy["hp"], enemy["block"], enemy["weak"], enemy["vulnerable"]}
    end

    z = State.zones!(state, "p")

    assert {z.hand, z.draw, z.discard, z.exhaust} ==
             {expected["hand"], expected["draw"], expected["discard"], expected["exhaust"]}

    assert {State.actor!(state, "p").weak, State.actor!(state, "p").energy} ==
             {expected["weak"], expected["energy"]}

    assert state.rng.state == expected["rng_state"]
  end
end
