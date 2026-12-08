defmodule Spire.ThirdEyeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.ThirdEye
  @fixtures __DIR__ |> Path.join("fixtures/third_eye.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp state(zones, energy, block, seed),
    do:
      State.new(
        %{
          "p" => Actor.new(:player, 10, 10, energy: energy, block: block),
          "e" => Actor.new(:enemy, 40, 40)
        },
        seed
      )
      |> State.put_zones("p", zones)

  test "192 actual Python scenarios compare every Scry selection, payment and capped Block before inspection" do
    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          ThirdEye.definitions() ++ [idle()],
          Map.new(example["draw"] ++ ["held", "old"], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        state(
          Zones.new(
            hand: [key, "held"],
            draw: example["draw"],
            discard: ["old"],
            draw_blocked: example["blocked"]
          ),
          example["energy"],
          example["block"],
          example["seed"]
        )

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      if example["played"] do
        {waiting, _} = CardPlay.play(initial, catalog, "p", action)
        assert State.actor!(waiting, "p").block == example["waiting"]["block"]
        assert State.actor!(waiting, "p").energy == example["waiting"]["energy"]

        if waiting.pending_choice do
          assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])
          assert waiting.pending_choice.candidates == example["waiting"]["revealed"]
          assert State.zones!(waiting, "p").playing == [key]
          preview = CardPlay.preview(initial, catalog, "p", action)
          assert preview.status == :requires_chance
          assert preview.observation.actors["p"].block == example["waiting"]["block"]
          assert preview.observation.pending_choice == nil
        end

        for result <- example["results"] do
          done =
            if waiting.pending_choice do
              preview = Choices.preview(waiting, result["selected"], combat: true)

              {done, trace} =
                Choices.resolve(
                  Codec.decode_state(Codec.encode_state(waiting)),
                  result["selected"],
                  combat: true
                )

              assert preview == %{observation: State.observe(done), trace: trace}
              done
            else
              waiting
            end

          expected = result["after"]
          zones = State.zones!(done, "p")
          assert zones.hand == expected["hand"]
          assert zones.draw == expected["draw"]
          assert zones.discard == expected["discard"]
          assert zones.playing == []
          assert State.actor!(done, "p").block == expected["block"]
          assert State.actor!(done, "p").energy == expected["energy"]
          assert done.rng.state == expected["rng_state"]
          assert TurnStats.get(done, "p").skills_played == 1
          assert TurnStats.get(done, "p").cards_drawn == 0
          assert Codec.decode_state(Codec.encode_state(done)) == done
        end
      end
    end

    for card <- ThirdEye.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.character == :watcher
      assert card.rarity == :common
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "capped Block queues its actual gain before Scry, then fuels Body Slam after the choice" do
    catalog =
      Catalog.new(
        Cards.definitions() ++ [idle()],
        %{"eye" => "BGThirdEye+", "slam" => "BGBody Slam", "a" => "idle", "b" => "idle"}
      )

    initial =
      state(Zones.new(hand: ["eye", "slam"], draw: ["a", "b"]), 1, 19, 42)
      |> Reactions.register(
        "actual-block",
        Trigger.new(
          :block_gained,
          Effect.gain_energy("p", Quantity.as(:energy, Quantity.event_amount(:block)))
        )
      )

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("eye"))
    assert State.actor!(waiting, "p").block == 20
    assert State.actor!(waiting, "p").energy == 0
    assert length(waiting.reactions.pending) == 1
    assert Reactions.available(waiting) == []
    {selected, _} = Choices.resolve(waiting, [], combat: true)
    [id] = Reactions.available(selected)
    {funded, _} = Reactions.resolve(selected, id)
    assert State.actor!(funded, "p").energy == 1
    {hit, _} = CardPlay.play(funded, catalog, "p", Action.play_card("slam", "e"))
    assert State.actor!(hit, "e").hp == 20
    assert State.actor!(hit, "p").energy == 0
    assert State.zones!(hit, "p").known_top == ["b", "a"]
  end
end
