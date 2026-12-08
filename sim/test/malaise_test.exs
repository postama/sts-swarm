defmodule Spire.MalaiseTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Poison,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Malaise
  alias Spire.Content.BoardGame.Powers.{Distraction, FeelNoPain}
  @fixtures __DIR__ |> Path.join("fixtures/malaise.json") |> File.read!() |> :json.decode()

  test "48 actual Python cases compare all 352 legal X/target outcomes across both versions and token caps" do
    assert length(@fixtures["cases"]) == 48
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["outcomes"]))) == 352

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Malaise.definitions(), %{key => key})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
            "e0" => Actor.new(:enemy, 100, 100, weak: example["weak"]),
            "e1" => Actor.new(:enemy, 100, 100, weak: example["weak"])
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))

      {state, _} =
        Program.run(state, Effect.apply_poison("e1", Quantity.literal(:poison, example["pool"])))

      actions =
        Enum.map(example["outcomes"], &Action.play_card(key, "e#{&1["target"]}", &1["x_energy"]))

      assert MapSet.new(CardPlay.legal_actions(state, catalog, "p")) == MapSet.new(actions)

      for {action, expected} <- Enum.zip(actions, example["outcomes"]) do
        {done, trace} =
          CardPlay.play(Codec.decode_state(Codec.encode_state(state)), catalog, "p", action)

        assert CardPlay.preview(state, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        for {enemy, i} <- Enum.with_index(expected["enemies"]) do
          assert State.actor!(done, "e#{i}").weak == enemy["weak"]
          assert Poison.count(done, "e#{i}") == enemy["poison"]
          assert State.actor!(done, "e#{i}").hp == 100
        end

        assert State.actor!(done, "p").energy == expected["energy"]
        assert State.zones!(done, "p").exhaust == expected["exhaust"]
        assert State.zones!(done, "p").discard == []
        assert done.rng.state == expected["rng_state"]

        assert Enum.filter(trace, &(&1.op in [:apply_weak, :apply_poison])) |> Enum.map(& &1.op) ==
                 [:apply_weak, :apply_poison]

        assert TurnStats.get(done, "p").cards_played == 1
        assert TurnStats.get(done, "p").skills_played == 1
      end
    end

    assert Card.upgraded(Malaise.base()) == Malaise.upgraded()

    for card <- Malaise.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "zero X still Exhausts; upgrade adds both tokens, with actual changes triggering Block only after cleanup" do
    for card <- Malaise.definitions(), weak <- [0, 3], pool <- [0, 30] do
      catalog = Catalog.new(Malaise.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 100, 100, weak: weak, block: 7)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {state, _} =
        Program.run(
          state,
          Program.sequence([
            Effect.apply_poison("e", Quantity.literal(:poison, pool)),
            PowerChange.new(
              :apply_power,
              "p",
              Distraction.definition(),
              Quantity.literal(:count, 2)
            ),
            PowerChange.new(
              :apply_power,
              "p",
              FeelNoPain.definition(),
              Quantity.literal(:count, 1)
            )
          ])
        )

      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e", 0))
      assert State.zones!(queued, "p").exhaust == ["copy"]
      assert State.actor!(queued, "e").block == 7
      assert State.actor!(queued, "p").block == 0
      assert State.actor!(queued, "p").energy == 0
      assert List.last(trace).op == :card_cleanup
      bonus = if card.key == "BGMalaise+", do: 1, else: 0
      assert State.actor!(queued, "e").weak == min(3, weak + bonus)
      assert Poison.count(queued, "e") == min(30, pool + bonus)
      token_added = bonus == 1 and (weak == 0 or pool == 0)
      assert length(queued.reactions.pending) == if(token_added, do: 2, else: 1)

      done =
        Enum.reduce(queued.reactions.pending, queued, fn _, current ->
          [id | _] = Reactions.available(current)
          {next, _} = Reactions.resolve(current, id)
          next
        end)

      assert State.actor!(done, "p").block == if(token_added, do: 3, else: 1)
    end
  end
end
