defmodule Spire.UnloadTest do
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
    Effect,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Shivs,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Unload
  alias Spire.Content.BoardGame.Powers.Accuracy
  @fixtures __DIR__ |> Path.join("fixtures/unload.json") |> File.read!() |> :json.decode()

  defp assert_snapshot(state, expected, key) do
    enemy = State.actor!(state, "e")
    player = State.actor!(state, "p")

    assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"]}

    assert Shivs.count(state, "p") == expected["shivs"]
    waiting = expected["pending"] > 0
    assert state.pending_choice != nil == waiting
    offset = if waiting, do: 1, else: 0
    assert TurnStats.get(state, "p").cards_played == expected["cards"] - offset
    assert TurnStats.get(state, "p").attacks_played == expected["attacks"] - offset

    if waiting do
      assert State.zones!(state, "p").playing == [key]
      assert Choices.available(state) == ["e"]
    else
      assert State.zones!(state, "p").hand == expected["hand"]
      assert State.zones!(state, "p").discard == expected["discard"]
      assert State.zones!(state, "p").playing == []
    end

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "256 Python sequences compare initial hit and each boosted token with explicit parent timing distinction" do
    assert length(@fixtures["cases"]) == 256
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])

      catalog =
        Catalog.new(Unload.definitions() ++ [idle], %{card.key => card.key, "old" => "idle"})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 1, strength: 1, weak: example["weak"]),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key], discard: ["old"]))
        |> Shivs.put("p", example["shivs"])

      {state, _} =
        Program.run(
          state,
          PowerChange.new(
            :apply_power,
            "p",
            Accuracy.definition(),
            Quantity.literal(:count, example["accuracy"])
          )
        )

      action = Action.play_card(card.key, "e")
      {waiting, trace} = CardPlay.play(state, catalog, "p", action)
      assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
      [first | rest] = example["checkpoints"]
      assert_snapshot(waiting, first, card.key)

      Enum.reduce(rest, waiting, fn expected, current ->
        {next, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(current)), "e", combat: true)

        assert Choices.preview(current, "e", combat: true) == Choices.result(next, trace)
        assert_snapshot(next, expected, card.key)
        next
      end)

      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "each token chooses a fresh living target and only the physical parent emits a card fact" do
    catalog = Catalog.new(Unload.definitions(), %{"copy" => "BGUnload"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "a" => Actor.new(:enemy, 2, 2),
        "b" => Actor.new(:enemy, 3, 3),
        "c" => Actor.new(:enemy, 5, 5)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> Shivs.put("p", 3)
      |> Reactions.register(
        "attack",
        Trigger.new(:attack_played, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )
      |> Reactions.register(
        "card",
        Trigger.new(:card_played, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
      )

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "a"))
    assert Choices.available(waiting) == ["b", "c"]
    {waiting, _} = Choices.resolve(waiting, "b", combat: true)
    assert State.actor!(waiting, "b").hp == 1
    {waiting, _} = Choices.resolve(waiting, "b", combat: true)
    assert Choices.available(waiting) == ["c"]

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "c", combat: true)

    assert Choices.preview(waiting, "c", combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert State.actor!(done, "c").hp == 3
    assert Shivs.count(done, "p") == 0
    assert State.zones!(done, "p").discard == ["copy"]
    assert TurnStats.get(done, "p").attacks_played == 4
    assert TurnStats.get(done, "p").cards_played == 1
    assert Enum.count(done.reactions.pending, &(&1.trigger == "attack")) == 4
    assert Enum.count(done.reactions.pending, &(&1.trigger == "card")) == 1
  end

  test "victory during the first hit or a token stops later targeting and completes the parent once" do
    for {hp, expected_attacks} <- [{2, 1}, {5, 3}] do
      catalog = Catalog.new(Unload.definitions(), %{"copy" => "BGUnload"})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, hp, hp)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Shivs.put("p", 3)

      state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1
        )

      {combat, _} = Combat.step(combat, {:play, Action.play_card("copy", "e")})

      done =
        Enum.reduce_while(1..3, combat, fn _, current ->
          if current.phase == :won do
            {:halt, current}
          else
            preview = Combat.preview(current, {:choose_enemy, "e"})

            {next, trace} =
              Combat.step(Codec.decode_combat(Codec.encode_combat(current)), {:choose_enemy, "e"})

            assert preview ==
                     if(next.state.pending_choice,
                       do: %{
                         observation: Combat.observe(next),
                         trace: trace,
                         status: :requires_choice
                       },
                       else: %{observation: Combat.observe(next), trace: trace}
                     )

            {:cont, next}
          end
        end)

      assert done.phase == :won
      assert done.state.pending_choice == nil
      assert Combat.legal_actions(done) == []
      assert Shivs.count(done.state, "p") == 0
      assert State.zones!(done.state, "p").discard == ["copy"]
      assert TurnStats.get(done.state, "p").cards_played == 1
      assert TurnStats.get(done.state, "p").attacks_played == expected_attacks
    end
  end

  test "both variants require one Energy; their upgrade changes only the token bonus" do
    assert Card.upgraded(Unload.base()) == Unload.upgraded()

    for card <- Unload.definitions() do
      catalog = Catalog.new(Unload.definitions(), %{"copy" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      end
    end
  end
end
