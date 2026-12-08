defmodule Spire.DeadlyPoisonTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Event,
    Poison,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.DeadlyPoison
  @fixtures __DIR__ |> Path.join("fixtures/deadly_poison.json") |> File.read!() |> :json.decode()
  defp poison(id, n), do: Effect.apply_poison(id, Quantity.literal(:poison, n))

  defp snapshot(state, expected) do
    for {enemy, i} <- Enum.with_index(expected["enemies"]) do
      actor = State.actor!(state, "e#{i}")

      assert {actor.hp, actor.block, Poison.count(state, "e#{i}")} ==
               {enemy["hp"], enemy["block"], enemy["poison"]}
    end

    assert State.actor!(state, "p").energy == expected["energy"]
    assert TurnStats.get(state, "p").cards_played == expected["cards"]
    assert TurnStats.get(state, "p").attacks_played == expected["attacks"]
    assert State.zones!(state, "p").hand == expected["hand"]
    assert State.zones!(state, "p").discard == expected["discard"]
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "72 Python scenarios compare both costs, shared-cap contention and the later Poison callback" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(DeadlyPoison.definitions(), %{key => key})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
            "e0" => Actor.new(:enemy, 100, 100, block: 7),
            "e1" => Actor.new(:enemy, 100, 100, block: 7)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))

      {state, _} =
        Program.run(
          state,
          Program.sequence([poison("e0", example["target"]), poison("e1", example["other"])])
        )

      action = Action.play_card(key, "e0")
      assert action in CardPlay.legal_actions(state, catalog, "p") == example["played"]

      after_play =
        if example["played"] do
          {next, trace} = CardPlay.play(state, catalog, "p", action)

          assert CardPlay.preview(state, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
          state
        end

      snapshot(after_play, example["after_play"])

      queued =
        Reactions.record(after_play, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

      done =
        case Reactions.available(queued) do
          [] ->
            queued

          [id] ->
            {next, trace} = Reactions.resolve(queued, id)

            assert Reactions.preview(queued, id) == %{
                     observation: State.observe(next),
                     trace: trace
                   }

            next
        end

      snapshot(done, example["after_proc"])
    end

    assert Cards.fetch!("BGDeadlyPoison") == DeadlyPoison.base()
    assert Card.upgraded(DeadlyPoison.base()) == DeadlyPoison.upgraded()

    for card <- DeadlyPoison.definitions() do
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "another enemy can occupy the entire shared pool, and its death permits a later card to add Poison" do
    catalog =
      Catalog.new(DeadlyPoison.definitions(), %{
        "first" => "BGDeadlyPoison+",
        "second" => "BGDeadlyPoison+"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e0" => Actor.new(:enemy, 100, 100),
        "e1" => Actor.new(:enemy, 2, 2)
      })
      |> State.put_zones("p", Zones.new(hand: ["first", "second"]))

    {state, _} = Program.run(state, poison("e1", 30))
    {state, trace} = CardPlay.play(state, catalog, "p", Action.play_card("first", "e0"))
    assert Enum.find(trace, &(&1.op == :apply_poison)).change == 0
    assert Poison.count(state, "e0") == 0
    {state, _} = Program.run(state, Effect.lose_hp("e1", Quantity.literal(:hp, 2)))
    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("second", "e0"))
    assert done.poison == %{"e0" => 1}
    assert TurnStats.get(done, "p").skills_played == 2
    assert TurnStats.get(done, "p").attacks_played == 0
  end

  test "the card adds a token without immediate HP loss, then lethal Poison ends combat before discard" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for card <- DeadlyPoison.definitions() do
      catalog =
        Catalog.new(DeadlyPoison.definitions() ++ [idle], %{"copy" => card.key, "held" => "idle"})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 1, 1, block: 9)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy", "held"]))

      state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}

      combat =
        Combat.new(
          state,
          catalog,
          "p",
          ["e"],
          %{"e" => Program.hits("e", ["p"], [Quantity.literal(:damage, 99)])},
          phase: :play,
          turn: 1
        )

      {combat, _} = Combat.step(combat, {:play, Action.play_card("copy", "e")})
      assert State.actor!(combat.state, "e").hp == 1
      assert State.actor!(combat.state, "e").block == 9
      {waiting, _} = Combat.step(combat, :end_turn)
      [{:reaction, id}] = Combat.legal_actions(waiting)
      preview = Combat.preview(waiting, {:reaction, id})

      {won, trace} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

      assert preview == %{observation: Combat.observe(won), trace: trace}
      assert won.phase == :won
      assert State.actor!(won.state, "p").hp == 10
      assert State.zones!(won.state, "p").hand == ["held"]
      assert State.zones!(won.state, "p").discard == ["copy"]
      assert won.state.poison == %{}
    end
  end
end
