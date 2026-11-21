defmodule Spire.CatalystTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Event,
    Poison,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Catalyst
  @fixtures __DIR__ |> Path.join("fixtures/catalyst.json") |> File.read!() |> :json.decode()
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
    zones = State.zones!(state, "p")

    assert {zones.hand, zones.discard, zones.exhaust} ==
             {expected["hand"], expected["discard"], expected["exhaust"]}

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "128 Python scenarios compare double/triple Poison, shared limits, affordability, Exhaust and later HP loss" do
    assert length(@fixtures["cases"]) == 128

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Catalyst.definitions(), %{key => key})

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

    assert Card.upgraded(Catalyst.base()) == Catalyst.upgraded()

    for {card, multiplier} <- [{Catalyst.base(), 1}, {Catalyst.upgraded(), 2}] do
      assert Cards.fetch!(card.key) == card
      assert Card.mechanics(card).body.amount.unit == :poison
      assert Card.mechanics(card).body.amount.factor == multiplier
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "Deadly Poison followed by two Catalyst copies reads the newly changed quantity on each play" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "start" => "BGDeadlyPoison+",
        "double" => "BGCatalyst",
        "triple" => "BGCatalyst+"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e0" => Actor.new(:enemy, 100, 100, block: 7)
      })
      |> State.put_zones("p", Zones.new(hand: ["start", "double", "triple"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("start", "e0"))
    assert Poison.count(state, "e0") == 1
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("double", "e0"))
    assert Poison.count(state, "e0") == 2
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("triple", "e0"))
    assert Poison.count(state, "e0") == 6
    assert State.zones!(state, "p").exhaust == ["double", "triple"]
    assert State.zones!(state, "p").discard == ["start"]
    assert TurnStats.get(state, "p").skills_played == 3
    assert TurnStats.get(state, "p").attacks_played == 0
    {done, _} = Program.run(state, Poison.proc())
    assert State.actor!(done, "e0").hp == 94
    assert State.actor!(done, "e0").block == 7
  end

  test "only actual added tokens produce debuff facts under the shared cap, and zero stays zero" do
    for {target, other, added} <- [{0, 0, 0}, {5, 20, 5}] do
      catalog = Catalog.new(Catalyst.definitions(), %{"copy" => "BGCatalyst+"})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e0" => Actor.new(:enemy, 100, 100),
          "e1" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {state, _} =
        Program.run(state, Program.sequence([poison("e0", target), poison("e1", other)]))

      state =
        Reactions.register(
          state,
          "debuff",
          Trigger.new(
            :debuff_applied,
            Effect.gain_energy("p", Quantity.as(:energy, Quantity.event_amount(:count)))
          )
        )

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e0"))
      assert Enum.find(trace, &(&1.op == :apply_poison)).change == added

      if added == 0 do
        assert done.poison == %{}
        assert Reactions.available(done) == []
      else
        assert Poison.count(done, "e0") == 10
        assert Poison.count(done, "e1") == 20
        [id] = Reactions.available(done)
        {resolved, _} = Reactions.resolve(done, id)
        assert State.actor!(resolved, "p").energy == 5
      end
    end
  end
end
