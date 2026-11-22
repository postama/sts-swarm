defmodule Spire.JudgmentTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  test "240 actual Python plays verify costs, threshold edges and cleanup corrections" do
    assert Spire.CatalogFixture.verify(Cards.Judgment, "judgment") == 240
    for card <- Cards.Judgment.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "base Ethereal Exhausts while the upgraded physical copy Retains" do
    for card <- Cards.Judgment.definitions() do
      catalog = Catalog.new(Cards.Judgment.definitions(), %{"c" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["c"]))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {ending, _} = Combat.step(combat, :end_turn)

      ready =
        Enum.reduce_while(1..10, ending, fn _, current ->
          if current.phase == :play and current.state.reactions.pending == [] do
            {:halt, current}
          else
            [action | _] = Combat.legal_actions(current)
            {next, _} = Combat.step(current, action)
            {:cont, next}
          end
        end)

      assert ready.phase == :play
      assert ready.turn == 2
      assert State.zones!(ready.state, "p").hand == if(card.retain, do: ["c"], else: [])
      assert State.zones!(ready.state, "p").exhaust == if(card.ethereal, do: ["c"], else: [])
      assert Codec.decode_combat(Codec.encode_combat(ready)) == ready
    end
  end

  test "lethal Skill clears defenses without HP-loss or damage reactions and still completes cleanup" do
    catalog = Catalog.new(Cards.Judgment.definitions(), %{"c" => "BGJudgment"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 7, 20, block: 20, vulnerable: 3)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    initial =
      Enum.reduce([:hp_lost, :damage_hp_lost, :block_broken, :hit_received], initial, fn event,
                                                                                         current ->
        Reactions.register(
          current,
          Atom.to_string(event),
          Trigger.new(event, Effect.lose_hp("p", Quantity.literal(:hp, 1)), actor: "e")
        )
      end)

    {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("c", "e"))
    assert State.outcome(done) == :won
    assert State.actor!(done, "p").hp == 10
    assert State.actor!(done, "p").energy == 0
    assert done.reactions.pending == []
    assert State.zones!(done, "p").discard == ["c"]
    consequence = Enum.find(trace, &(&1.op == :defeat_if_hp_at_most))
    assert consequence.hp_lost == 0
    assert consequence.hp_removed == 7
    assert consequence.block_consumed == 0
    assert consequence.tokens_cleared.block == 20
    assert consequence.tokens_cleared.vulnerable == 3
  end
end
