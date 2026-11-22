defmodule Spire.SelectionCountTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    CardRef,
    ChooseCards,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  defp state(hand),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: hand))

  defp choose(after_selection, maximum \\ 2) do
    ChooseCards.new(
      "p",
      :hand,
      Quantity.literal(:count, 0),
      Quantity.literal(:count, maximum),
      CardMove.new("p", CardRef.relative(:chosen), :hand, :discard, :manual_discard),
      timing: :simultaneous,
      after_selection: after_selection
    )
  end

  test "any-number catalog choices use the live hand size, including hands larger than 99" do
    for card <-
          Spire.Content.BoardGame.Cards.Concentrate.definitions() ++
            Spire.Content.BoardGame.Cards.StormOfSteel.definitions() do
      rule = Program.bind_targets(card.body, %{self: "p"})
      assert rule.maximum == Quantity.card_count("p", :hand, Spire.CardFilter.all([]))
      hand = Enum.map(1..100, &"copy-#{&1}")
      idle = Spire.Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      catalog = Spire.Catalog.new([idle], Map.new(hand, &{&1, "idle"}))
      {waiting, _} = Program.run(state(hand), rule, catalog: catalog)
      assert waiting.pending_choice.maximum == 100
      assert waiting.pending_choice.candidates == hand
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    end
  end

  test "single-card choices canonicalize timing without changing movement or events" do
    rule = choose(Program.sequence([]), 1)
    assert rule.timing == :ordered
    assert Program.mechanics(rule) == Program.mechanics(%{rule | timing: :ordered})
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    for selected <- [[], ["a"]] do
      {ordered, _} = Program.run(state(["a"]), rule)
      # Exercise the former simultaneous execution path independently of normalization.
      {simultaneous, _} = Program.run(state(["a"]), %{rule | timing: :simultaneous})
      assert Choices.resolve(ordered, selected) == Choices.resolve(simultaneous, selected)
    end
  end

  test "one post-selection effect uses the total count, including an explicit empty selection" do
    reward =
      Effect.gain_energy(
        "p",
        Quantity.add(
          Quantity.literal(:energy, 1),
          Quantity.as(:energy, Quantity.selection_count())
        )
      )

    rule = choose(reward)

    for selected <- [[], ["a"], ["a", "b"]] do
      {waiting, _} = Program.run(state(["a", "b"]), Codec.decode_rule(Codec.encode_rule(rule)))
      {next, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), selected)
      assert State.actor!(next, "p").energy == length(selected) + 1
      assert State.zones!(next, "p").discard == selected
      assert TurnStats.get(next, "p").discard_actions == if(selected == [], do: 0, else: 1)
      assert Enum.count(trace, &(&1.op == :gain_energy)) == 1

      assert Choices.preview(waiting, selected) == %{
               observation: State.observe(next),
               trace: trace
             }
    end
  end

  test "an empty candidate set still executes the zero-selection effect once without a choice" do
    rule =
      choose(
        Effect.gain_energy(
          "p",
          Quantity.add(
            Quantity.literal(:energy, 1),
            Quantity.as(:energy, Quantity.selection_count())
          )
        )
      )

    {next, trace} = Program.run(state([]), rule)
    assert next.pending_choice == nil
    assert State.actor!(next, "p").energy == 1
    assert Enum.map(trace, & &1.op) == [:choice_skipped, :gain_energy]
    assert Program.preview(state([]), rule) == %{observation: State.observe(next), trace: trace}
  end

  test "nested selections bind their own counts and preserve the outer continuation through exchange" do
    inner = choose(Effect.gain_block("p", Quantity.as(:block, Quantity.selection_count())), 1)

    outer =
      choose(
        Program.sequence([
          inner,
          Effect.gain_energy("p", Quantity.as(:energy, Quantity.selection_count()))
        ])
      )

    {waiting, _} = Program.run(state(["a", "b", "c"]), outer)
    {nested, _} = Choices.resolve(waiting, ["a", "b"])
    assert Choices.available(nested) == [[], ["c"]]
    assert State.actor!(nested, "p").energy == 0
    {next, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(nested)), ["c"])
    assert {State.actor!(next, "p").energy, State.actor!(next, "p").block} == {2, 1}
  end

  test "selection count is scoped and its unit cannot be silently changed in exchange" do
    assert_raise ArgumentError, fn -> Quantity.evaluate(Quantity.selection_count(), state([])) end
    rule = choose(Effect.gain_energy("p", Quantity.as(:energy, Quantity.selection_count())))
    encoded = Codec.encode_rule(rule) |> :json.decode()
    malformed = put_in(encoded, ["payload", "after_selection", "amount", "input", "unit"], "hp")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(malformed) |> IO.iodata_to_binary())
    end

    missing = update_in(encoded, ["payload"], &Map.delete(&1, "after_selection"))

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(missing) |> IO.iodata_to_binary())
    end
  end
end
