defmodule Spire.CardHistoryTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    CardHistory,
    CardPlay,
    Catalog,
    ChooseEnemy,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/card_history.json") |> File.read!() |> :json.decode()

  defp initial(hand) do
    State.new(%{"p" => Actor.new(:player, 10, 10, energy: 6), "e" => Actor.new(:enemy, 100, 100)})
    |> State.put_zones("p", Zones.new(hand: hand))
  end

  test "96 actual source play orders preserve immutable kind, cost and copy eligibility definitions" do
    assert length(@fixtures["cases"]) == 96

    for ex <- @fixtures["cases"] do
      empty = Program.sequence([])

      cards = [
        Card.new("a", Quantity.literal(:energy, 2), :attack, empty,
          copyable: ex["copyable"],
          replayable: ex["replayable"]
        ),
        Card.new("b", Quantity.literal(:energy, 1), :skill, empty,
          copyable: false,
          copyable_by_history: true,
          replayable: false
        ),
        Card.new("c", Quantity.literal(:energy, 0), :power, empty),
        Card.new("x", CardCost.x(), :skill, empty)
      ]

      catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

      done =
        Enum.reduce(ex["order"], initial(ex["order"]), fn copy, state ->
          action = Action.play_card(copy, nil, if(copy == "x", do: 0, else: nil))

          {next, _} =
            CardPlay.play(Codec.decode_state(Codec.encode_state(state)), catalog, "p", action)

          next
        end)

      assert Enum.map(done.card_history, & &1.source) == ex["order"]
      assert Enum.map(done.card_history, & &1.id) == [1, 2, 3, 4]
      assert done.next_card_history == 5
      assert done.card_play_snapshots == %{}
      assert State.actor!(done, "p").energy == ex["energy"]

      for {entry, expected} <- Enum.zip(done.card_history, ex["history"]) do
        assert entry.owner == "p"
        assert entry.card.key == expected["key"]
        assert Atom.to_string(entry.card.kind) == expected["kind"]
        assert entry.card.copyable == expected["copyable"]
        assert entry.card.replayable == expected["replayable"]
        assert entry.card.copyable_by_history == expected["copyable_by_history"]

        assert entry.card.printed_cost ==
                 if(expected["cost"] == -1,
                   do: CardCost.x(),
                   else: Quantity.literal(:energy, expected["cost"])
                 )
      end

      assert Codec.decode_state(Codec.encode_state(done)) == done
      refute Map.has_key?(State.observe(done), :card_play_snapshots)

      assert Enum.map(State.observe(done).card_history, & &1.card) ==
               Enum.map(done.card_history, &Card.mechanics(&1.card))

      reset = Reactions.reset_turn(done)
      assert reset.card_history == []
      assert reset.next_card_history == 5
    end
  end

  test "suspended plays remember their start definition even if the physical copy upgrades before completion" do
    own = Target.relative(:self)

    up =
      Card.new(
        "probe+",
        Quantity.literal(:energy, 2),
        :skill,
        Effect.gain_block(own, Quantity.literal(:block, 2))
      )

    base =
      Card.new(
        "probe",
        Quantity.literal(:energy, 1),
        :skill,
        ChooseEnemy.new(own, :enemy, Effect.gain_block(own, Quantity.literal(:block, 1))),
        upgrade: up
      )

    catalog = Catalog.new([base, up], %{"copy" => base.key})
    {waiting, _} = CardPlay.play(initial(["copy"]), catalog, "p", Action.play_card("copy"))
    assert [started] = waiting.card_history
    assert started.card == base
    assert waiting.card_play_snapshots["copy"].card == base
    upgraded = Catalog.upgrade_copy(catalog, "copy")
    waiting = %{waiting | pending_choice: %{waiting.pending_choice | catalog: upgraded}}
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e")
    assert State.actor!(done, "p").block == 1
    assert Catalog.card!(upgraded, "copy") == up
    assert [entry] = done.card_history
    assert entry.card == base
    assert done.card_play_snapshots == %{}
  end

  test "free copies record separate ineligible definitions before the original and do not retain active snapshots" do
    card = Spire.Content.BoardGame.Cards.ThirdEye.base()
    catalog = Catalog.new([card], %{"copy" => card.key})
    rule = Spire.Autoplay.new("p", "copy", :hand, copies: 1)
    {done, _} = Program.run(initial(["copy"]), rule, catalog: catalog)
    assert [copy, original] = done.card_history
    assert copy.card.kind == :skill
    refute copy.card.copyable
    refute copy.card.copyable_by_history
    assert original.card == card
    assert original.source == "copy"
    assert done.card_play_snapshots == %{}
    assert CardHistory.complete(done, "p", "copy") == done
  end

  test "players share play order, and turn reset refuses an unfinished chance-boundary play" do
    card = Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"p-copy" => card.key, "q-copy" => card.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["p-copy"]))
      |> State.put_zones("q", Zones.new(hand: ["q-copy"]))

    {state, _} = CardPlay.play(state, catalog, "q", Action.play_card("q-copy"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("p-copy"))
    assert Enum.map(state.card_history, & &1.owner) == ["q", "p"]
    assert CardHistory.validate_state!(Codec.decode_state(Codec.encode_state(state))) == state

    draw =
      Card.new(
        "draw",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
      )

    draws = Catalog.new([draw, card], %{"copy" => draw.key, "hidden" => card.key})

    initial =
      initial(["copy"]) |> State.put_zones("p", Zones.new(hand: ["copy"], draw: ["hidden"]))

    {:chance, pending, _, _} =
      CardPlay.preview_transition(initial, draws, "p", Action.play_card("copy"))

    assert map_size(pending.card_play_snapshots) == 1
    assert length(pending.card_history) == 1
    assert_raise ArgumentError, fn -> Reactions.reset_turn(pending) end
  end

  test "worker exchange rejects repeated history IDs and unowned active snapshots" do
    card = Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    state = CardHistory.record(initial([]), "p", nil, card)
    doc = :json.decode(Codec.encode_state(state))

    bad =
      put_in(
        doc,
        ["payload", "card_history"],
        doc["payload"]["card_history"] ++ doc["payload"]["card_history"]
      )

    assert_raise ArgumentError, fn ->
      Codec.decode_state(:json.encode(bad) |> IO.iodata_to_binary())
    end

    bad = put_in(doc, ["payload", "next_card_history"], 1)

    assert_raise ArgumentError, fn ->
      Codec.decode_state(:json.encode(bad) |> IO.iodata_to_binary())
    end

    active = CardHistory.start(initial([]), "p", "absent", card)
    assert_raise ArgumentError, fn -> CardHistory.validate_state!(active) end
  end

  test "a nested history entry follows the caller's preceding effects in the trace" do
    card =
      Card.new(
        "probe",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
      )

    catalog = Catalog.new([card], %{"copy" => card.key})

    rule =
      Program.sequence([
        Effect.gain_block("p", Quantity.literal(:block, 2)),
        Spire.Autoplay.new("p", "copy", :hand)
      ])

    state = initial(["copy"])
    {done, trace} = Program.run(state, rule, catalog: catalog)

    assert Enum.find_index(trace, &(&1.op == :gain_block)) <
             Enum.find_index(trace, &(&1.op == :card_body_started))

    assert State.actor!(done, "p").block == 3

    assert Program.preview(state, rule, catalog: catalog) == %{
             observation: State.observe(done),
             trace: trace
           }
  end
end
