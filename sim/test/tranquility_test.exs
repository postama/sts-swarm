defmodule Spire.TranquilityTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Tranquility
  @fixtures __DIR__ |> Path.join("fixtures/tranquility.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "72 Python legal-play cases compare stance entry, ignored re-entry, payment, Retain and Exhaust" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Tranquility.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [example["key"]],
            retained: if(example["retained"], do: [example["key"]], else: [])
          )
        )

      action = Action.play_card(example["key"])

      assert CardPlay.legal_actions(initial, catalog, "p") ==
               if(example["played"], do: [action], else: [])

      done =
        if example["played"] do
          {done, trace} = CardPlay.play(initial, catalog, "p", action)

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(done),
                   trace: trace
                 }

          done
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          initial
        end

      assert State.stance!(done, "p") == stance(example["after"]["stance"])
      assert State.actor!(done, "p").energy == example["after"]["energy"]

      assert TurnStats.get(done, "p").stance_changes ==
               if(example["after"]["changed"], do: 1, else: 0)

      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").exhaust == example["after"]["exhaust"]
      assert State.zones!(done, "p").retained == example["after"]["retained"]
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Tranquility.definitions() do
      assert card.retain
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "a second Calm entry is ignored while both copies still Exhaust and trigger the two Powers" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for {card, cost} <- [{Tranquility.base(), 1}, {Tranquility.upgraded(), 0}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle], %{
          "feel" => "BGFeel No Pain",
          "dark" => "BGDark Embrace",
          "first" => card.key,
          "second" => card.key,
          "a" => "idle",
          "b" => "idle"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 5),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_stance("p", :wrath)
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["feel", "dark", "first", "second"],
            draw: ["a", "b"],
            known_top: ["b", "a"]
          )
        )

      {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("feel"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("first"))
      assert State.stance!(queued, "p") == :calm
      assert State.actor!(queued, "p").block == 0
      assert length(Reactions.available(queued)) == 2
      ready = drain(Codec.decode_state(Codec.encode_state(queued)), catalog)
      assert State.actor!(ready, "p").block == 1
      {queued, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("second"))
      assert Enum.find(trace, &(&1.op == :change_stance)).changed == false
      assert State.actor!(queued, "p").energy == 2 - 2 * cost
      assert TurnStats.get(queued, "p").stance_changes == 1
      done = drain(queued, catalog)
      assert State.actor!(done, "p").block == 2
      assert State.zones!(done, "p").hand == ["b", "a"]
      assert State.zones!(done, "p").exhaust == ["first", "second"]
    end
  end

  test "Retain carries Tranquility into the next turn, where leaving Wrath prevents the next end penalty" do
    for card <- Tranquility.definitions() do
      catalog = Catalog.new(Tranquility.definitions(), %{"copy" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {state, _} = Program.run(combat.state, StanceChange.new("p", :wrath))
      {next_turn, _} = Spire.CombatTestHelper.end_turn_and_resolve(%{combat | state: state})
      assert State.actor!(next_turn.state, "p").hp == 9
      assert State.zones!(next_turn.state, "p").retained == ["copy"]

      {calm, _} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(next_turn)),
          {:play, Action.play_card("copy")}
        )

      assert State.stance!(calm.state, "p") == :calm
      assert State.zones!(calm.state, "p").retained == []
      assert State.zones!(calm.state, "p").exhaust == ["copy"]
      {done, _} = Combat.step(calm, :end_turn)
      assert State.actor!(done.state, "p").hp == 9
      assert State.stance!(done.state, "p") == :calm
    end
  end

  defp drain(state, catalog) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id, catalog: catalog)
        drain(next, catalog)
    end
  end
end
