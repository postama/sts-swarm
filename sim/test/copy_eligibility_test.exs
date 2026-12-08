defmodule Spire.CopyEligibilityTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Card, CardFilter, CardPlay, Catalog, Codec, Program, Quantity, State, Zones}

  test "80 actual Python eligibility cases preserve kind, copy, replay and history distinctions" do
    cases =
      __DIR__
      |> Path.join("fixtures/copy_eligibility.json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    assert length(cases) == 80

    for example <- cases do
      kind = Enum.find(CardFilter.kinds(), &(Atom.to_string(&1) == example["kind"]))

      card =
        Card.new("probe", Quantity.literal(:energy, 2), kind, Program.sequence([]),
          copyable: example["copyable"],
          replayable: example["replayable"],
          copyable_by_history: example["copyable_by_history"],
          playable: example["playable"]
        )

      assert CardFilter.evaluate(CardFilter.replay_eligible(), card) == example["replay_eligible"]

      assert CardFilter.evaluate(CardFilter.history_copy_eligible(), card) ==
               example["history_copy_eligible"]

      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      traits = CardFilter.traits(card)
      assert traits.copyable == example["copyable"]
      assert traits.replayable == example["replayable"]
      assert traits.copyable_by_history == example["copyable_by_history"]
      quantity = Quantity.card_bonus("p", traits, :damage)
      rule = Spire.Effect.damage("e", quantity)
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    end
  end

  test "copy eligibility does not grant manual play permission and malformed boolean traits fail" do
    card =
      Card.new("probe", Quantity.literal(:energy, 0), :attack, Program.sequence([]),
        playable: false
      )

    assert CardFilter.evaluate(CardFilter.replay_eligible(), card)

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    assert CardPlay.legal_actions(state, Catalog.new([card], %{"c" => card.key}), "p") == []

    for flag <- [:copyable, :replayable, :copyable_by_history] do
      assert_raise ArgumentError, fn ->
        Card.new("bad", Quantity.literal(:energy, 0), :skill, Program.sequence([]), [{flag, 1}])
      end
    end
  end
end
