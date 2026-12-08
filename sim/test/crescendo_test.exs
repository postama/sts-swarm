defmodule Spire.CrescendoTest do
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
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Crescendo
  @fixtures __DIR__ |> Path.join("fixtures/crescendo.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "144 Python legal plays compare all stances, Energy caps, Retain, draws and restrictions" do
    assert length(@fixtures["cases"]) == 144

    for example <- @fixtures["cases"] do
      catalog =
        Catalog.new(
          Crescendo.definitions() ++ [idle()],
          %{example["key"] => example["key"], "a" => "idle", "b" => "idle"}
        )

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
            draw: ["a", "b"],
            known_top: ["b", "a"],
            draw_blocked: example["blocked"],
            retained: if(example["retained"], do: [example["key"]], else: [])
          )
        )

      action = Action.play_card(example["key"])
      assert example["played"]
      assert CardPlay.legal_actions(initial, catalog, "p") == [action]
      {done, trace} = CardPlay.play(initial, catalog, "p", action)

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert State.stance!(done, "p") == stance(example["after"]["stance"])
      assert State.actor!(done, "p").energy == example["after"]["energy"]

      assert TurnStats.get(done, "p").stance_changes ==
               if(example["after"]["changed"], do: 1, else: 0)

      for zone <- [:hand, :draw, :exhaust, :retained] do
        assert Map.fetch!(State.zones!(done, "p"), zone) == example["after"][Atom.to_string(zone)]
      end

      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Crescendo.definitions() do
      assert card.retain
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end

    refute Card.mechanics(Crescendo.base()) == Card.mechanics(Crescendo.upgraded())
  end

  test "Wrath and the Calm refund are public before an unknown upgraded draw" do
    catalog =
      Catalog.new(
        Crescendo.definitions() ++ [idle()],
        %{"copy" => "BGCrescendo+", "a" => "idle", "b" => "idle"}
      )

    states =
      for {draw, seed} <- [{["a", "b"], 0}, {["b", "a"], 42}] do
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 5), "e" => Actor.new(:enemy, 40, 40)},
          seed
        )
        |> State.put_stance("p", :calm)
        |> State.put_zones("p", Zones.new(hand: ["copy"], draw: draw))
      end

    previews = Enum.map(states, &CardPlay.preview(&1, catalog, "p", Action.play_card("copy")))
    assert length(Enum.uniq(previews)) == 1
    preview = hd(previews)
    assert preview.status == :requires_chance
    assert preview.observation.actors["p"].energy == 6
    assert preview.observation.stances["p"] == Stance.mechanics(:wrath)
    assert preview.observation.zones["p"].playing == ["copy"]
    assert preview.observation.zones["p"].exhaust == []
    assert preview.blocked_effect.amount == %{op: :literal, unit: :count, value: 1}

    for state <- states do
      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert State.stance!(done, "p") == :wrath
      assert State.zones!(done, "p").hand == [List.last(State.zones!(state, "p").draw)]
      assert Enum.find(trace, &(&1.op == :gain_energy)).energy_change == 1
    end
  end

  test "Retained copies enter Wrath, draw before Exhaust abilities, boost later hits and absorb the end penalty" do
    for {card, drawn} <- [{Crescendo.base(), 0}, {Crescendo.upgraded(), 1}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle()], %{
          "feel" => "BGFeel No Pain+",
          "dark" => "BGDark Embrace",
          "first" => card.key,
          "second" => card.key,
          "sleeves" => "BGFlyingSleeves",
          "a" => "idle",
          "b" => "idle",
          "c" => "idle",
          "d" => "idle"
        })

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_zones("p", Zones.new(hand: ["first", "second", "sleeves"]))

      combat =
        Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {retained, _} = Combat.step(combat, :end_turn)

      assert Enum.sort(State.zones!(retained.state, "p").retained) == [
               "first",
               "second",
               "sleeves"
             ]

      state =
        State.put_zones(
          retained.state,
          "p",
          Zones.new(
            hand: ["first", "second", "sleeves", "feel", "dark"],
            retained: ["first", "second", "sleeves"],
            draw: ["a", "b", "c", "d"],
            known_top: ["d", "c", "b", "a"]
          )
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("first"))
      assert State.stance!(queued, "p") == :wrath
      assert State.actor!(queued, "p").block == 0
      assert State.zones!(queued, "p").hand == ["second", "sleeves"] ++ Enum.take(["d"], drawn)
      assert length(Reactions.available(queued)) == 2
      ready = drain(Codec.decode_state(Codec.encode_state(queued)), catalog)
      {queued, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("second"))
      refute Enum.find(trace, &(&1.op == :change_stance)).changed
      done = drain(queued, catalog)
      assert State.actor!(done, "p").block == 2
      assert TurnStats.get(done, "p").stance_changes == 1
      assert State.zones!(done, "p").exhaust == ["first", "second"]

      assert State.zones!(done, "p").hand ==
               ["sleeves"] ++ Enum.take(["d", "c", "b", "a"], 2 + 2 * drawn)

      {done, trace} = CardPlay.play(done, catalog, "p", Action.play_card("sleeves", "e"))
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [2, 2]
      {next, trace} = Spire.CombatTestHelper.end_turn_and_resolve(%{retained | state: done})
      penalty = Enum.find(trace, &(&1.op == :damage and &1.target == "p"))
      assert {penalty.amount, penalty.block_consumed, penalty.hp_lost} == {1, 1, 0}
      assert State.actor!(next.state, "p").hp == 10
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
