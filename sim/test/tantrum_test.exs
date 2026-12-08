defmodule Spire.TantrumTest do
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
  alias Spire.Content.BoardGame.Cards.Tantrum
  @fixtures __DIR__ |> Path.join("fixtures/tantrum.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "upgrade uses the shared uniform repeated-hit encoding" do
    hits = Card.mechanics(Tantrum.upgraded()).body.effects |> hd()
    assert hits.amounts == [%{op: :literal, unit: :damage, value: 1}]
    assert hits.count == %{op: :literal, unit: :count, value: 2}
    assert Codec.decode_card(Codec.encode_card(Tantrum.upgraded())) == Tantrum.upgraded()
  end

  test "384 Python plays compare hit groups before Wrath, payment, Calm refunds and physical top-deck placement" do
    assert length(@fixtures["cases"]) == 384

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Tantrum.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: example["energy"],
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      action = Action.play_card(example["key"], "e")

      assert CardPlay.legal_actions(initial, catalog, "p") ==
               if(example["played"], do: [action], else: [])

      done =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert Enum.find_index(trace, &(&1.op == :hit)) <
                   Enum.find_index(trace, &(&1.op == :change_stance))

          assert Enum.find_index(trace, &(&1.op == :change_stance)) <
                   Enum.find_index(trace, &(&1.op == :move_card))

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          assert State.zones!(next, "p").known_top == [example["key"]]
          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          initial
        end

      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after"]["hp"], example["after"]["block"], example["after"]["vulnerable"]}

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.stance!(done, "p") == stance(example["after"]["stance"])

      assert TurnStats.get(done, "p").stance_changes ==
               if(example["after"]["changed"], do: 1, else: 0)

      for zone <- [:hand, :draw, :discard] do
        assert Map.fetch!(State.zones!(done, "p"), zone) == example["after"][Atom.to_string(zone)]
      end

      assert State.zones!(done, "p").playing == []
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Tantrum.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "official FAQ ordering places Tantrum on top before Rushdown draws the same physical copy again" do
    for {card, second_hits} <- [{Tantrum.base(), [3]}, {Tantrum.upgraded(), [2, 2]}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle()], %{
          "rush" => "BGRushdown",
          "calm" => "BGTranquility+",
          "copy" => card.key,
          "idle" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["rush", "calm", "copy"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      zones = State.zones!(combat.state, "p")

      combat = %{
        combat
        | state:
            State.put_zones(combat.state, "p", %{zones | draw: ["idle"], known_top: ["idle"]})
      }

      {combat, _} = Combat.step(combat, {:play, Action.play_card("rush")})
      {combat, _} = Combat.step(combat, {:play, Action.play_card("calm")})
      {queued, _} = Combat.step(combat, {:play, Action.play_card("copy", "e")})
      assert State.actor!(queued.state, "e").hp == 96
      assert State.actor!(queued.state, "e").vulnerable == 0
      assert State.actor!(queued.state, "p").energy == 3
      assert State.stance!(queued.state, "p") == :wrath
      assert State.zones!(queued.state, "p").draw == ["idle", "copy"]
      assert State.zones!(queued.state, "p").known_top == ["copy", "idle"]
      assert State.zones!(queued.state, "p").playing == []
      [id] = Reactions.available(queued.state)

      {ready, trace} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(queued)), {:reaction, id})

      assert Combat.preview(queued, {:reaction, id}) == %{
               observation: Combat.observe(ready),
               trace: trace
             }

      assert State.zones!(ready.state, "p").hand == ["copy", "idle"]
      {done, trace} = Combat.step(ready, {:play, Action.play_card("copy", "e")})
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == second_hits
      assert State.actor!(done.state, "e").hp == 96 - Enum.sum(second_hits)
      assert State.actor!(done.state, "p").energy == 2
      assert State.zones!(done.state, "p").draw == ["copy"]
      assert State.zones!(done.state, "p").hand == ["idle"]
      assert Reactions.available(done.state) == []
    end
  end

  test "known Tantrum placement remains observable when the rest of the Rushdown draw requires chance" do
    for card <- Tantrum.definitions() do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle()], %{
          "rush" => "BGRushdown",
          "copy" => card.key,
          "a" => "idle",
          "b" => "idle"
        })

      queued =
        for {draw, seed} <- [{["a", "b"], 0}, {["b", "a"], 42}] do
          initial =
            State.new(
              %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 100, 100)},
              seed
            )
            |> State.put_zones("p", Zones.new(hand: ["rush", "copy"], draw: draw))

          {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("rush"))
          {next, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
          assert State.zones!(next, "p").known_top == ["copy"]
          next
        end

      previews =
        Enum.map(queued, fn state ->
          [id] = Reactions.available(state)
          Reactions.preview(state, id, catalog: catalog)
        end)

      assert length(Enum.uniq(previews)) == 1
      preview = hd(previews)
      assert preview.status == :requires_chance
      assert preview.observation.zones["p"].hand == ["copy"]
      assert preview.observation.zones["p"].known_top == []

      for state <- queued do
        [id] = Reactions.available(state)
        {done, _} = Reactions.resolve(state, id, catalog: catalog)
        assert length(State.zones!(done, "p").hand) == 2
        assert List.first(State.zones!(done, "p").hand) == "copy"
      end
    end
  end

  test "immediate victory skips the remaining hits, stance entry and printed top-deck placement" do
    for card <- Tantrum.definitions(), from <- [:calm, :wrath], another <- [false, true] do
      catalog = Catalog.new(Tantrum.definitions(), %{"copy" => card.key})
      actors = %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 10)}
      actors = if another, do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)), else: actors

      initial =
        State.new(actors)
        |> State.put_stance("p", from)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert Enum.any?(trace, &(&1.op == :change_stance)) == another
      assert State.stance!(done, "p") == if(another, do: :wrath, else: from)
      assert State.actor!(done, "p").energy == if(another and from == :calm, do: 2, else: 0)
      assert State.zones!(done, "p").draw == if(another, do: ["copy"], else: [])
      assert State.zones!(done, "p").discard == if(another, do: [], else: ["copy"])
      if another, do: assert(State.actor!(done, "other").hp == 40)

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("copy", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end

    for example <- @fixtures["terminal_examples"] do
      assert example["python_draw"] == [example["key"]]
      assert example["python_stance"] == "wrath"
      assert example["python_energy"] == 2
    end
  end
end
