defmodule Spire.CardAbilitiesTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/intrinsic.json") |> File.read!() |> :json.decode()
  @events %{
    "card_drawn" => :card_drawn,
    "card_exhausted" => :card_exhausted,
    "manual_card_discarded" => :manual_card_discarded
  }

  defp card(key, event, amount) do
    Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]),
      intrinsic: [
        Trigger.new(
          event,
          Effect.gain_block(
            Target.relative(:self),
            Quantity.literal(:block, amount)
          )
        )
      ]
    )
  end

  defp state(zones, block \\ 0) do
    State.new(
      %{
        "p" => Actor.new(:player, 10, 10, energy: 3, block: block),
        "e" => Actor.new(:enemy, 20, 20)
      },
      42
    )
    |> State.put_zones("p", zones)
  end

  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id)
        drain(next)
    end
  end

  test "12 basic intrinsic outcomes agree with actual Python hook paths" do
    for example <- @fixtures["cases"] do
      event = @events[example["event"]]
      card = card("hook", event, example["amount"])
      catalog = Catalog.new([card, idle()], %{"hook" => "hook", "idle" => "idle"})

      zones =
        if event == :card_drawn,
          do: Zones.new(draw: ["idle", "hook"]),
          else: Zones.new(hand: ["hook", "idle"])

      initial = state(zones, example["initial"]) |> CardAbilities.sync(catalog, "p")
      assert CardAbilities.sync(initial, catalog, "p") == initial

      rule =
        case event do
          :card_drawn -> Effect.draw("p", Quantity.literal(:count, 2))
          :card_exhausted -> CardMove.new("p", "hook", :hand, :exhaust)
          :manual_card_discarded -> CardMove.new("p", "hook", :hand, :discard, :manual_discard)
        end

      {queued, _} = Program.run(initial, rule)
      assert State.actor!(queued, "p").block == example["initial"]
      assert length(queued.reactions.pending) == 1
      assert Codec.decode_state(Codec.encode_state(queued)) == queued
      next = drain(queued)
      assert State.actor!(next, "p").block == example["block"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert State.zones!(next, "p").exhaust == example["exhaust"]
      assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
      assert Card.mechanics(%{card | key: "different-name"}) == Card.mechanics(card)
    end
  end

  test "combat installs hooks before opening draws and round-trips their pending reactions" do
    card = card("hook", :card_drawn, 2)
    catalog = Catalog.new([card], %{"a" => "hook", "b" => "hook"})

    combat =
      Combat.new(
        state(Zones.new(draw: ["a", "b"])),
        catalog,
        "p",
        ["e"],
        %{"e" => Program.sequence([])},
        hand_size: 2
      )

    assert length(Map.keys(combat.state.reactions.triggers)) == 2
    {started, _} = Combat.start(combat)
    assert length(started.state.reactions.pending) == 2
    assert Codec.decode_combat(Codec.encode_combat(started)) == started
    assert Enum.all?(Combat.legal_actions(started), &match?({:reaction, _}, &1))
  end

  test "played-card Exhaust installs hooks before cleanup and waits until printed text ends" do
    body =
      Effect.lose_block(Target.relative(:self), Quantity.resource(Target.relative(:self), :block))

    card =
      Card.new("hook", Quantity.literal(:energy, 0), :skill, body,
        destination: :exhaust,
        intrinsic: [
          Trigger.new(
            :card_exhausted,
            Effect.gain_block(
              Target.relative(:self),
              Quantity.literal(:block, 3)
            )
          )
        ]
      )

    catalog = Catalog.new([card], %{"a" => "hook", "b" => "hook"})
    initial = state(Zones.new(hand: ["a", "b"]), 5)
    {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    assert State.actor!(queued, "p").block == 0
    assert length(queued.reactions.pending) == 1

    assert CardPlay.preview(initial, catalog, "p", Action.play_card("a")) ==
             %{observation: State.observe(queued), trace: trace}

    assert State.actor!(drain(queued), "p").block == 3
    assert State.zones!(queued, "p").hand == ["b"]
  end

  test "manual-discard hooks ignore end-turn and played cleanup discards" do
    card = card("hook", :manual_card_discarded, 2)
    catalog = Catalog.new([card], %{"a" => "hook"})

    for {from, reason} <- [{:hand, :end_turn}, {:playing, :cleanup}] do
      initial = state(Zones.new([{from, ["a"]}])) |> CardAbilities.sync(catalog, "p")
      {next, _} = CardMove.resolve(initial, CardMove.new("p", "a", from, :discard, reason))
      assert next.reactions.pending == []
    end
  end

  test "upgrade refreshes future hooks while preserving old queued bodies and external triggers" do
    upgraded = card("upgraded", :card_exhausted, 4)
    base = %{card("base", :card_exhausted, 1) | upgrade: upgraded}
    catalog = Catalog.new([base, upgraded], %{"a" => "base", "b" => "base"})

    initial =
      state(Zones.new(hand: ["a", "b"]))
      |> Reactions.register("external", Trigger.new(:turn_start, Program.sequence([])))
      |> CardAbilities.sync(catalog, "p")

    {queued, _} = CardMove.resolve(initial, CardMove.new("p", "a", :hand, :exhaust))
    upgraded_catalog = Catalog.upgrade_copy(catalog, "a")
    updated = CardAbilities.sync(queued, upgraded_catalog, "p")
    assert updated.reactions.pending == queued.reactions.pending
    assert Map.has_key?(updated.reactions.triggers, "external")
    assert State.actor!(drain(updated), "p").block == 1
    {returned, _} = CardMove.resolve(drain(updated), CardMove.new("p", "a", :exhaust, :hand))
    {exhausted, _} = CardMove.resolve(returned, CardMove.new("p", "a", :hand, :exhaust))
    assert State.actor!(drain(exhausted), "p").block == 5

    removed =
      State.put_zones(updated, "p", Zones.new(hand: ["b"]))
      |> CardAbilities.sync(upgraded_catalog, "p")

    assert map_size(removed.reactions.triggers) == 2
    assert length(removed.reactions.pending) == 1
    assert State.actor!(drain(removed), "p").block == 1
  end

  test "dormant hidden-copy definitions and counters are excluded from observations and previews" do
    a = card("one", :card_drawn, 1)
    b = card("other", :card_drawn, 5)
    ca = Catalog.new([a], %{"secret-a" => "one"})
    cb = Catalog.new([b], %{"secret-b" => "other"})
    sa = state(Zones.new(draw: ["secret-a"])) |> CardAbilities.sync(ca, "p")
    sb = state(Zones.new(draw: ["secret-b"])) |> CardAbilities.sync(cb, "p")

    sa = %{
      sa
      | reactions: %{
          sa.reactions
          | turn_uses: Map.new(sa.reactions.triggers, fn {id, _} -> {id, 1} end)
        }
    }

    assert State.observe(sa) == State.observe(sb)
    draw = Effect.draw("p", Quantity.literal(:count, 1))
    assert Program.preview(sa, draw) == Program.preview(sb, draw)
    assert Codec.encode_state(sa) != Codec.encode_state(sb)
    {drawn, _} = Resolver.resolve(sa, draw)
    assert map_size(State.observe(drawn).reactions.triggers) == 1
  end

  test "intrinsic templates reject global events, other-copy filters and unresolved enemy targets" do
    body = Program.sequence([])

    for trigger <- [
          Trigger.new(:turn_start, body),
          Trigger.new(:card_drawn, body, card: "other-copy"),
          Trigger.new(:card_drawn, body, actor: "other-actor")
        ] do
      assert_raise ArgumentError, fn ->
        Card.new("bad", Quantity.literal(:energy, 0), :skill, body, intrinsic: [trigger])
      end
    end

    assert_raise KeyError, fn ->
      Card.new("bad", Quantity.literal(:energy, 0), :skill, body,
        intrinsic: [
          Trigger.new(
            :card_drawn,
            Effect.damage(Target.relative(:target), Quantity.literal(:damage, 1))
          )
        ]
      )
    end

    source_move =
      Trigger.new(
        :card_drawn,
        CardMove.new(Target.relative(:self), CardRef.relative(:source), :hand, :exhaust)
      )

    card = Card.new("self", Quantity.literal(:energy, 0), :skill, body, intrinsic: [source_move])
    assert Codec.decode_card(Codec.encode_card(card)) == card
    assert hd(Card.mechanics(card).intrinsic).card == %{binding: :source}
  end
end
