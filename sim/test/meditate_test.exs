defmodule Spire.MeditateTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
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
  alias Spire.Content.BoardGame.Cards.Meditate
  alias Spire.Content.BoardGame.Powers.MentalFortress
  @fixtures __DIR__ |> Path.join("fixtures/meditate.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp state(zones, energy \\ 3, seed \\ 42),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: energy), "e" => Actor.new(:enemy, 40, 40)},
        seed
      )
      |> State.put_zones("p", zones)

  test "144 Python plays compare every discard choice, cost, recovery, Retain, Calm and restriction" do
    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          Meditate.definitions() ++ [idle()],
          Map.new(["held" | example["discard"]], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        state(
          Zones.new(hand: [key, "held"], discard: example["discard"], retained: ["held"]),
          example["energy"],
          example["seed"]
        )
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == (example["results"] != [])

      if example["results"] != [] do
        {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
        preview = CardPlay.preview(initial, catalog, "p", action)
        assert preview.observation == State.observe(waiting)
        assert preview.trace == trace
        selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
        assert selections == Enum.map(example["results"], & &1["selected"])
        assert Codec.decode_state(Codec.encode_state(waiting)) == waiting

        if waiting.pending_choice do
          assert State.actor!(waiting, "p").energy == example["energy"] - 1
          assert State.stance!(waiting, "p") == String.to_existing_atom(example["stance"])
          assert Map.get(waiting.powers, "p", %{}) == %{}
          assert State.zones!(waiting, "p").playing == [key]
          refute key in waiting.pending_choice.candidates
        end

        for result <- example["results"] do
          done =
            if waiting.pending_choice do
              {done, _} =
                Choices.resolve(
                  Codec.decode_state(Codec.encode_state(waiting)),
                  result["selected"]
                )

              done
            else
              waiting
            end

          expected = result["after"]
          zones = State.zones!(done, "p")
          assert zones.hand == expected["hand"]
          assert zones.discard == expected["discard"]
          assert zones.retain_grants == expected["grants"]
          assert zones.retained == expected["retained"]
          assert zones.playing == []
          assert State.actor!(done, "p").energy == expected["energy"]
          assert done.turn_stats["p"].skills_played == 1
          assert done.turn_stats["p"].attacks_played == 0
          assert done.turn_stats["p"].cards_drawn == 0
          assert State.stance!(done, "p") == :calm

          assert Map.get(done.turn_stats["p"] || %{}, :stance_changes, 0) > 0 ==
                   expected["changed"]

          assert get_in(done.powers, ["p", "BGConclusionPower", :stacks]) ==
                   expected["conclusion"]

          assert length(CardPlay.legal_actions(done, catalog, "p")) == expected["legal_plays"]
          assert done.rng.state == expected["rng_state"]
          assert Codec.decode_state(Codec.encode_state(done)) == done
        end
      end
    end

    for card <- Meditate.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.kind == :skill
      assert card.rarity == :uncommon
      assert card.character == :watcher
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  defp combat(state, catalog) do
    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

    Combat.new(
      state,
      catalog,
      "p",
      ["e"],
      %{"e" => Effect.damage("p", Quantity.literal(:damage, 2))},
      phase: :play,
      turn: 1,
      hand_size: 1
    )
  end

  test "recovered ordinary copies survive one discard, fuel next turn, and lose temporary Retain before enemy actions" do
    catalog =
      Catalog.new(
        Meditate.definitions() ++ [idle()],
        %{"m" => "BGMeditate+", "held" => "idle", "a" => "idle", "b" => "idle", "drawn" => "idle"}
      )

    initial =
      state(
        Zones.new(hand: ["m", "held"], discard: ["a", "b"], draw: ["drawn"], known_top: ["drawn"])
      )
      |> State.put_stance("p", :wrath)

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          MentalFortress.definition(),
          Quantity.literal(:count, 1)
        )
      )

    initial =
      Reactions.register(
        initial,
        "enemy-boundary",
        Trigger.new(:enemy_turn_start, Program.sequence([]))
      )

    {waiting, _} = Combat.step(combat(initial, catalog), {:play, Action.play_card("m")})
    {chosen, _} = Combat.step(waiting, {:choose_cards, ["a", "b"]})
    [id] = Reactions.available(chosen.state)
    {played, _} = Combat.step(chosen, {:reaction, id})
    assert State.actor!(played.state, "p").block == 1
    assert State.stance!(played.state, "p") == :calm
    assert Combat.legal_actions(played) == [:end_turn]
    {ending, _} = Combat.step(played, :end_turn)
    assert Combat.legal_actions(ending) == [{:discard, "held"}]
    {boundary, _} = Combat.step(ending, {:discard, "held"})
    zones = State.zones!(boundary.state, "p")
    assert zones.hand == ["a", "b"]
    assert zones.retained == ["a", "b"]
    assert zones.retain_grants == []
    refute Map.has_key?(boundary.state.powers["p"], "BGConclusionPower")
    [enemy] = Reactions.available(boundary.state)

    {next, _} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(boundary)), {:reaction, enemy})

    assert next.turn == 2
    assert State.actor!(next.state, "p").hp == 9
    assert State.zones!(next.state, "p").hand == ["a", "b", "drawn"]
    assert {:play, Action.play_card("a")} in Combat.legal_actions(next)
    {ending, _} = Combat.step(next, :end_turn)
    assert Combat.legal_actions(ending) == [{:discard, "a"}, {:discard, "b"}, {:discard, "drawn"}]
  end

  test "recovery grants no draw fact and cannot choose the Meditate still being played" do
    catalog =
      Catalog.new(Meditate.definitions() ++ [idle()], %{"m" => "BGMeditate", "a" => "idle"})

    initial =
      state(Zones.new(hand: ["m"], discard: ["a"]))
      |> Reactions.register(
        "draw-only",
        Trigger.new(:card_drawn, Effect.lose_hp("p", Quantity.literal(:hp, 5)))
      )

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("m"))
    assert Choices.available(waiting) == [["a"]]
    {done, _} = Choices.resolve(waiting, ["a"])
    assert State.actor!(done, "p").hp == 10
    assert Reactions.available(done) == []
    assert State.zones!(done, "p").discard == ["m"]
    assert State.zones!(done, "p").hand == ["a"]
  end
end
