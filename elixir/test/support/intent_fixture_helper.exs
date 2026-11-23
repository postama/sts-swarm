defmodule Spire.IntentFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Catalog,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    State,
    Zones
  }

  def verify(name, module \\ nil) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      definitions = if module, do: module.definitions(), else: []
      key = example["key"]
      cards = if key == :null, do: [], else: [key]

      actors =
        Map.new(0..2, fn i ->
          hp = if i == example["dead"], do: 0, else: 100

          {"e#{i}",
           Actor.new(:enemy, hp, 100,
             block: Map.get(example, "enemy_block", 0),
             weak: Map.get(example, "enemy_weak", 0),
             vulnerable: Map.get(example, "vulnerable", 0)
           )}
        end)
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: 3,
            block: example["block"],
            strength: Map.get(example, "strength", 0),
            weak: Map.get(example, "weak", 0)
          )
        )

      state =
        State.new(actors, example["seed"])
        |> State.put_zones("p", Zones.new(hand: cards))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

      state =
        if Map.has_key?(example, "rows") do
          state =
            Enum.with_index(example["rows"])
            |> Enum.reduce(state, fn {row, i}, state ->
              Spire.EnemyLayout.put_row(state, "e#{i}", row)
            end)

          Spire.EnemyLayout.put_boss(state, "e#{example["boss"]}")
        else
          state
        end

      state =
        if example["dexterity"] == 0 do
          state
        else
          elem(
            PowerChange.resolve(
              state,
              PowerChange.new(
                :apply_power,
                "p",
                Spire.Content.BoardGame.Powers.Dexterity.definition(),
                Quantity.literal(:count, example["dexterity"])
              )
            ),
            0
          )
        end

      rules =
        Map.new(Enum.with_index(example["counts"]), fn {count, i} ->
          body =
            if count == 0 do
              Program.sequence([])
            else
              Program.hits(
                "e#{i}",
                ["p"],
                List.duplicate(Quantity.literal(:damage, example["damage"]), count)
              )
            end

          {"e#{i}", body}
        end)

      catalog = Catalog.new(definitions, Map.new(cards, &{&1, &1}))
      combat = Combat.new(state, catalog, "p", ["e0", "e1", "e2"], rules, phase: :play, turn: 1)

      assert Enum.map(0..2, &Quantity.evaluate(Quantity.intended_hits("e#{&1}"), combat.state)) ==
               example["hits"]

      assert Quantity.evaluate(Quantity.shared(:attacking_enemy_count), combat.state) ==
               example["attackers"]

      assert Codec.decode_combat(Codec.encode_combat(combat)) == combat

      if module do
        action = {:play, Action.play_card(key)}
        assert action in Combat.legal_actions(combat)
        {done, trace} = Combat.step(combat, action)
        expected = example["after"]
        assert Enum.map(0..2, &State.actor!(done.state, "e#{&1}").hp) == expected["enemy_hp"]

        for field <- [:block, :weak, :vulnerable] do
          expected_key = if field == :vulnerable, do: "vulnerable", else: "enemy_#{field}"

          if Map.has_key?(expected, expected_key),
            do:
              assert(
                Enum.map(0..2, &Map.fetch!(State.actor!(done.state, "e#{&1}"), field)) ==
                  expected[expected_key]
              )
        end

        assert State.actor!(done.state, "p").weak ==
                 Map.get(expected, "weak", Map.get(example, "weak", 0))

        assert State.actor!(done.state, "p").block == expected["block"]
        assert State.actor!(done.state, "p").energy == expected["energy"]
        zones = State.zones!(done.state, "p")

        assert {zones.hand, zones.discard, zones.exhaust} ==
                 {expected["hand"], expected["discard"], expected["exhaust"]}

        assert done.state.rng.state == expected["rng_state"]

        assert Combat.preview(combat, action) == %{
                 observation: Combat.observe(done),
                 trace: trace
               }

        assert Codec.decode_combat(Codec.encode_combat(done)) == done
      end
    end

    length(cases)
  end
end
