defmodule Spire.SkewerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Skewer
  alias Spire.Content.BoardGame.Powers.Envenom
  @fixtures __DIR__ |> Path.join("fixtures/skewer.json") |> File.read!() |> :json.decode()

  test "96 Python cases compare all 352 X choices, repeated modifiers and zero-hit status cleanup" do
    assert length(@fixtures["cases"]) == 96
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["outcomes"]))) == 352

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Skewer.definitions(), %{key => key})

      state =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: example["energy"],
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 200, 200,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))

      actions = Enum.map(example["outcomes"], &Action.play_card(key, "e", &1["x_energy"]))
      assert CardPlay.legal_actions(state, catalog, "p") == actions

      for {action, expected} <- Enum.zip(actions, example["outcomes"]) do
        {done, trace} =
          CardPlay.play(Codec.decode_state(Codec.encode_state(state)), catalog, "p", action)

        assert CardPlay.preview(state, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        p = State.actor!(done, "p")
        e = State.actor!(done, "e")

        assert {e.hp, e.block, e.vulnerable, p.weak, p.energy} ==
                 {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                  expected["energy"]}

        assert State.zones!(done, "p").discard == expected["discard"]
        assert done.rng.state == expected["rng_state"]

        assert Enum.count(trace, &(&1.op == :hit)) ==
                 action.x_energy + if(key == "BGSkewer", do: 1, else: 0)

        assert TurnStats.get(done, "p").cards_played == 1
        assert TurnStats.get(done, "p").attacks_played == 1
      end
    end

    assert Card.upgraded(Skewer.base()) == Skewer.upgraded()

    for card <- Skewer.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "zero X distinguishes a real base hit from zero upgraded hits while both count as one Attack" do
    for card <- Skewer.definitions() do
      catalog = Catalog.new(Skewer.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: 8, weak: 1),
          "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "attack",
          Trigger.new(:attack_played, Effect.gain_block("p", Quantity.literal(:block, 1)),
            actor: "p"
          )
        )

      {state, _} =
        Program.run(
          state,
          PowerChange.new(:apply_power, "p", Envenom.definition(), Quantity.literal(:count, 1))
        )

      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e", 0))
      base = card.key == "BGSkewer"
      assert State.actor!(queued, "e").hp == if(base, do: 91, else: 100)
      assert State.actor!(queued, "p").weak == 0
      assert State.actor!(queued, "e").vulnerable == 0
      assert Enum.count(trace, &(&1.op == :hit)) == if(base, do: 1, else: 0)
      assert length(queued.reactions.pending) == if(base, do: 2, else: 1)
      assert queued.poison == %{}
      assert State.zones!(queued, "p").discard == ["copy"]

      done =
        Enum.reduce(queued.reactions.pending, queued, fn _, current ->
          [id | _] = Reactions.available(current)
          {next, _} = Reactions.resolve(current, id)
          next
        end)

      assert done.poison == if(base, do: %{"e" => 1}, else: %{})
      assert State.actor!(done, "p").block == 1
      assert TurnStats.get(done, "p").attacks_played == 1
    end
  end

  test "a defeated target stops later hits without redirecting them or undoing full X payment" do
    catalog = Catalog.new(Skewer.definitions(), %{"copy" => "BGSkewer"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6, strength: 2, weak: 1),
        "a" => Actor.new(:enemy, 2, 2, vulnerable: 1),
        "b" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))

    {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "a", 6))
    assert State.actor!(done, "p").energy == 0
    assert State.actor!(done, "p").weak == 0
    assert State.actor!(done, "a").hp == 0
    assert State.actor!(done, "a").vulnerable == 0
    assert State.actor!(done, "b").hp == 100
    assert Enum.count(trace, &(&1.op == :hit)) == 1
    assert State.zones!(done, "p").discard == ["copy"]
  end
end
