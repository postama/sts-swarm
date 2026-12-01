defmodule Spire.RunReplayTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, Catalog, Codec, Run, RunItems, RunMap, State}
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
