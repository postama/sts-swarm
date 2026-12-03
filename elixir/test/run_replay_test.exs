defmodule Spire.RunReplayTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Codec,
    ModelObservation,
    Program,
    Quantity,
    Run,
    RunItems,
    RunMap,
    State,
    Target
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.RunMap.Room

  @cases __DIR__ |> Path.join("fixtures/run_events.json") |> File.read!() |> :json.decode()

  for {scenario, index} <- Enum.with_index(@cases["scenarios"]) do
    @scenario scenario
    test "settled Event decisions match the recorded expectations #{index + 1}" do
      run = @scenario["initial"] |> fixture_run() |> Run.step({:enter_room, "event"})

      Enum.reduce(@scenario["replay"], run, fn frame, run ->
        seen = Run.observe(run)

        options =
          seen.legal_actions
          |> Enum.flat_map(fn
            {:event, key} -> [key]
            {:event, key, _payment} -> [key]
            _ -> []
          end)
          |> Enum.uniq()
          |> Enum.sort()

        assert options == (frame["printed_legal_event_options"] || frame["legal_event_options"])

        run =
          Enum.reduce(frame["actions"], run, fn action, run ->
            action = action!(action)
            assert action in Run.legal_actions(run)
            checkpoint = Codec.decode_run(Codec.encode_run(run))
            assert Run.step(checkpoint, action) == Run.step(run, action)
            Run.step(run, action)
          end)

        expected = Map.merge(frame["after"], frame["rule_after_overrides"] || %{})
        assert snapshot(run, expected["deck"]) == expected
        run
      end)
    end
  end

  test "mapped combat, reward claim, travel, and Rest replay against Python" do
    fixture = __DIR__ |> Path.join("fixtures/run_route.json") |> File.read!() |> :json.decode()
    source = Target.relative(:self)
    target = Target.relative(:target)
    body = Program.hits(source, [target], [Quantity.literal(:damage, 100)])
    card = Card.new("replay-strike", Quantity.literal(:energy, 1), :attack, body, target: :enemy)
    decks = %{normal: Enum.map(fixture["normal_deck"], &Cards.fetch!/1)}
    state = State.new(%{"p" => Actor.new(:player, 5, 10, gold: 3)})

    items =
      RunItems.new(state, "p", Catalog.new([card], %{"strike" => card.key}), ["strike"],
        decks: decks
      )

    map =
      RunMap.new(
        [
          %Room{key: "fight", kind: :combat, row: 0},
          %Room{key: "rest", kind: :campfire, row: 1}
        ],
        [{"fight", "rest"}],
        "fight"
      )

    run =
      Run.new(items, %{exordium: map},
        encounter_decks: %{exordium: %{combat: [fixture["encounter"]]}}
      )

    run = put_in(run.items.state.actors["p"].hp, 5)

    Enum.reduce(fixture["frames"], run, fn frame, before ->
      action = route_action(before, frame["action"])
      assert action == Codec.decode_run_action(Codec.encode_run_action(action))
      worker = Codec.decode_run(Codec.encode_run(before))
      assert worker == before

      if frame["action"] == ["reveal_normal"] do
        assert %{status: :requires_resolution, blocked_effect: %{op: :reward_reveal}} =
                 Run.preview(before, action)
      end

      next = Run.step(before, action)
      assert Run.step(worker, action) == next
      model = ModelObservation.observe(next)

      assert model.legal_actions.items ==
               MapSet.new(Run.legal_actions(next))

      actual = Enum.map(Run.legal_actions(next), &reference_action(next, &1))
      assert Enum.sort(actual) == Enum.sort(frame["legal"])
      assert route_snapshot(next, frame["after"]) == frame["after"]
      next
    end)
  end

  defp route_action(_run, ["enter", room]), do: {:enter_room, room}
  defp route_action(_run, ["begin_combat"]), do: :begin_combat

  defp route_action(run, ["play"]) do
    {:combat, {:play, Action.play_card("strike", hd(run.combat.enemy_order))}}
  end

  defp route_action(_run, ["finish_combat"]), do: :finish_combat
  defp route_action(_run, ["claim_gold"]), do: {:claim_reward, :gold}
  defp route_action(_run, ["reveal_normal"]), do: {:reveal_reward, :normal}

  defp route_action(_run, ["claim_normal", index]),
    do: {:claim_reward, :normal, {:claim_run_reward, index}}

  defp route_action(_run, ["rest"]), do: :rest

  defp reference_action(_run, {:enter_room, room}), do: ["enter", room]
  defp reference_action(_run, {:combat, {:play, _}}), do: ["play"]
  defp reference_action(_run, {:combat, :end_turn}), do: ["end_turn"]
  defp reference_action(_run, {:claim_reward, :gold}), do: ["claim_gold"]
  defp reference_action(_run, {:reveal_reward, :normal}), do: ["reveal_normal"]

  defp reference_action(_run, {:claim_reward, :normal, {:claim_run_reward, index}}),
    do: ["claim_normal", index]

  defp reference_action(_run, {:skip_reward, kind}), do: ["skip", Atom.to_string(kind)]

  defp reference_action(run, {:smith, copy}),
    do: ["smith", Catalog.card!(run.items.catalog, run.items.state, copy).key]

  defp reference_action(_run, action) when is_atom(action), do: [Atom.to_string(action)]

  defp route_snapshot(run, expected) do
    seen = Run.observe(run)
    actor = seen.items.state.actors["p"]
    offer = get_in(seen, [:rewards, :revealed, :normal, :cards]) || []

    assert offer == Enum.map(expected["offer"], &Card.mechanics(Cards.fetch!(&1)))

    snapshot = %{
      "position" => seen.position,
      "hp" => actor.hp,
      "gold" => actor.gold,
      "master_deck" =>
        Enum.map(run.items.deck, &Catalog.card!(run.items.catalog, run.items.state, &1).key),
      "unrevealed" => Enum.map(seen.rewards.unrevealed, &Atom.to_string/1),
      "offer" => expected["offer"]
    }

    if seen.combat do
      combat = run.combat
      player = seen.combat.state.actors["p"]
      enemy = seen.combat.state.actors[hd(combat.enemy_order)]
      zones = seen.combat.state.zones["p"]

      Map.put(snapshot, "combat", %{
        "hp" => player.hp,
        "enemy_hp" => enemy.hp,
        "energy" => player.energy,
        "hand" => Enum.map(zones.hand, &Catalog.card!(combat.catalog, combat.state, &1).key),
        "winner" => if(seen.combat.phase == :won, do: "player", else: :null)
      })
    else
      snapshot
    end
  end

  defp fixture_run(input) do
    definitions =
      (input["deck"] ++ input["curses"])
      |> Enum.flat_map(fn key ->
        card = Cards.fetch!(key)
        if card.upgrade, do: [card, card.upgrade], else: [card]
      end)
      |> Enum.uniq_by(& &1.key)

    copies = input["deck"] |> Enum.with_index() |> Map.new(fn {key, i} -> {"c#{i}", key} end)
    deck = Enum.map(0..(length(input["deck"]) - 1), &"c#{&1}")
    catalog = Catalog.new(definitions, copies)
    actor = Actor.new(:player, input["hp"], 12, gold: input["gold"], block: input["block"])
    state = State.new(%{"p" => actor}, input["event_seed"])

    items =
      RunItems.new(state, "p", catalog, deck,
        decks: %{curse: Enum.map(input["curses"], &Cards.fetch!/1)}
      )

    map = RunMap.new([%Room{key: "event", kind: :event, row: 0}], [], "event")
    run = Run.new(items, %{exordium: map}, event_decks: %{exordium: [input["event"]]})
    put_in(run.items.state.actors["p"], actor)
  end

  defp action!(["event", key]), do: {:event, key}
  defp action!(["event_card", key, copy]), do: {:event, key, {:card, copy}}
  defp action!(["deck_choice", copies]), do: {:item, {:choose_run_cards, copies}}
  defp action!(["lock_die"]), do: {:item, :lock_event_die}

  defp snapshot(run, expected_deck) do
    seen = Run.observe(run)
    actor = seen.items.state.actors["p"]

    assert Enum.map(seen.items.deck, &elem(&1, 1)) ==
             Enum.map(expected_deck, &Card.mechanics(Cards.fetch!(&1)))

    %{
      "hp" => actor.hp,
      "gold" => actor.gold,
      "block" => actor.block,
      "deck" =>
        Enum.map(run.items.deck, &Catalog.card!(run.items.catalog, run.items.state, &1).key),
      "curse_count" => seen.items.deck_counts.curse,
      "die_face" => seen.items.state.die.face || :null,
      "event_open" => not is_nil(seen.event)
    }
  end
end
