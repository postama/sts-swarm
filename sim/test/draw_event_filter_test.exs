defmodule Spire.DrawEventFilterTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    Catalog,
    Codec,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/draw_event_filters.json")
            |> File.read!()
            |> :json.decode()
  defp state do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: 1),
      "q" => Actor.new(:player, 10, 10),
      "e" => Actor.new(:enemy, 10, 10)
    })
    |> State.put_zones("p", Zones.new())
  end

  defp event(owner \\ "p", copy \\ "drawn"),
    do: Event.new(:card_drawn, owner, Quantity.literal(:count, 1), copy)

  test "40 Python predicates preserve kind-or-tag matching and missing-definition behavior" do
    assert length(@fixtures["cases"]) == 40

    for example <- @fixtures["cases"] do
      parts =
        Enum.map(example["kinds"], &CardFilter.kind(String.to_existing_atom(&1))) ++
          Enum.map(example["tags"], &CardFilter.tag(String.to_existing_atom(&1)))

      filter = if parts == [], do: nil, else: CardFilter.any(parts)
      trigger = Trigger.new(:card_drawn, Program.sequence([]), actor: "p", card_filter: filter)
      initial = Reactions.register(state(), "filtered", trigger)

      card =
        Card.new(
          "definition",
          Quantity.literal(:energy, 0),
          String.to_existing_atom(example["kind"]),
          Program.sequence([]),
          tags: if(example["tagged"], do: [:board_game_status], else: [])
        )

      matched = Reactions.record(initial, Event.with_card_definition(event(), card))
      assert Reactions.available(matched) != [] == example["matches"]
      missing = Reactions.record(initial, event())
      assert Reactions.available(missing) != [] == example["missing_matches"]
      assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
      assert Codec.decode_state(Codec.encode_state(matched)) == matched
      assert CardFilter.evaluate(CardFilter.tag(:board_game_status), card) == example["tagged"]
    end
  end

  test "owner, physical copy and trait filters combine without consuming uses for rejected events" do
    card =
      Card.new("status", Quantity.literal(:energy, 0), :status, Program.sequence([]),
        tags: [:board_game_status]
      )

    trigger =
      Trigger.new(:card_drawn, Effect.gain_energy("p", Quantity.literal(:energy, 1)),
        actor: "p",
        card: "eligible",
        card_filter: CardFilter.tag(:board_game_status),
        max_per_turn: 1
      )

    initial = Reactions.register(state(), "limited", trigger)

    rejected =
      initial
      |> Reactions.record(Event.with_card_definition(event("q", "eligible"), card))
      |> Reactions.record(Event.with_card_definition(event("p", "other"), card))
      |> Reactions.record(event("p", "eligible"))

    assert rejected.reactions.turn_uses == %{}
    matched = Reactions.record(rejected, Event.with_card_definition(event("p", "eligible"), card))
    assert matched.reactions.turn_uses["limited"] == 1
    assert length(Reactions.available(matched)) == 1
    repeated = Reactions.record(matched, Event.with_card_definition(event("p", "eligible"), card))
    assert length(Reactions.available(repeated)) == 1
  end

  test "mandatory draw payment can return a card before its captured traits trigger an ability" do
    alias Spire.Content.BoardGame.Cards.VoidCard
    catalog = Catalog.new(VoidCard.definitions(), %{"void" => "BGVoidCard"})

    initial =
      State.put_zones(state(), "p", Zones.new(draw: ["void"], known_top: ["void"]))
      |> Reactions.register(
        "status-drawn",
        Trigger.new(
          :card_drawn,
          Effect.gain_block("p", Quantity.literal(:block, 1)),
          actor: "p",
          card_filter: CardFilter.tag(:board_game_status)
        )
      )

    rule = Effect.draw("p", Quantity.literal(:count, 1))
    {queued, trace} = Program.run(initial, rule, catalog: catalog)
    assert State.actor!(queued, "p").energy == 0
    assert State.zones!(queued, "p").supply == ["void"]
    assert State.zones!(queued, "p").hand == []

    assert Program.preview(initial, rule, catalog: catalog) == %{
             observation: State.observe(queued),
             trace: trace
           }

    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(queued, id, catalog: catalog)
    assert State.actor!(done, "p").block == 1
  end
end
