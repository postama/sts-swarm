defmodule Spire.ShivHistoryTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardHistory,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    Shivs,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  @fixtures __DIR__
            |> Path.join("fixtures/shiv_history_copy.json")
            |> File.read!()
            |> :json.decode()

  defp apply_accuracy(state, owner, stacks) do
    {next, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          owner,
          Powers.Accuracy.definition(),
          Quantity.literal(:count, stacks)
        )
      )

    next
  end

  test "192 actual Shiv-to-Doppelganger transitions preserve the explicit provisional source history convention" do
    assert length(@fixtures["cases"]) == 192

    for ex <- @fixtures["cases"] do
      parent = Cards.fetch!(ex["parent"])
      catalog = Catalog.new([parent], %{parent.key => parent.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: 2, weak: ex["weak"]),
          "e" => Actor.new(:enemy, 100, 100, block: ex["block"], vulnerable: ex["vulnerable"])
        })
        |> State.put_zones("p", Zones.new(hand: [parent.key]))
        |> State.put_stance("p", String.to_existing_atom(ex["stance"]))
        |> Shivs.put("p", 1)
        |> apply_accuracy("p", ex["accuracy"])

      use = Shivs.use("p", "e", Quantity.literal(:damage, ex["bonus"]))
      {used, use_trace} = Program.run(state, use, catalog: catalog, combat: true)

      assert Program.preview(state, use, catalog: catalog, combat: true) == %{
               observation: State.observe(used),
               trace: use_trace
             }

      assert [%{owner: "p", source: nil, card: history}] = used.card_history

      assert history ==
               Shivs.surrogate("@shiv-token", Quantity.literal(:damage, ex["history_damage"]))

      assert TurnStats.get(used, "p").cards_played == 0
      assert TurnStats.get(used, "p").attacks_played == 1
      assert CardHistory.last_match(used, "p", 0, catalog).card == history
      action = Action.play_card(parent.key, nil, 0)
      assert action in CardPlay.legal_actions(used, catalog, "p")

      {done, trace} =
        CardPlay.play(Codec.decode_state(Codec.encode_state(used)), catalog, "p", action)

      expected = ex["after"]
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable, State.actor!(done, "p").weak,
              State.actor!(done, "p").energy} ==
               {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                expected["energy"]}

      assert {TurnStats.get(done, "p").cards_played, TurnStats.get(done, "p").attacks_played,
              Shivs.count(done, "p")} ==
               {expected["cards"], expected["attacks"], expected["shivs"]}

      assert Map.fetch!(State.zones!(done, "p"), parent.destination) == [parent.key]
      assert done.rng.state == expected["rng_state"]
      assert CardHistory.last_match(done, "p", 0, catalog).card == history

      assert CardPlay.preview(used, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "a copied Shiv history definition uses the copier's Strength and consumes no additional token" do
    parent = Cards.Doppelganger.base()
    catalog = Catalog.new([parent], %{"doppel" => parent.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 1),
        "q" => Actor.new(:player, 10, 10, strength: 8),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["doppel"]))
      |> State.put_zones("q", Zones.new())
      |> Shivs.put("q", 1)
      |> apply_accuracy("q", 2)
      |> apply_accuracy("p", 4)

    {used, _} =
      Program.run(state, Shivs.use("q", "e", Quantity.literal(:damage, 1)),
        catalog: catalog,
        combat: true
      )

    assert State.actor!(used, "e").hp == 88
    {done, _} = CardPlay.play(used, catalog, "p", Action.play_card("doppel", nil, 0))
    # Frozen source Accuracy/per-use bonus is provisional; Strength is never frozen.
    assert State.actor!(done, "e").hp == 83
    assert Shivs.count(done, "q") == 0
    assert Shivs.count(done, "p") == 0
    assert TurnStats.get(done, "q").cards_played == 0
    assert TurnStats.get(done, "q").attacks_played == 1
    assert CardHistory.last_match(done, "p", 0, catalog).owner == "q"
  end

  test "only used overflow Shivs enter history, and turn reset clears nonphysical history" do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new())
      |> Shivs.put("p", 5)

    {waiting, _} = Program.run(state, Shivs.gain("p", Quantity.literal(:count, 1)))
    assert waiting.card_history == []
    {skipped, _} = Choices.resolve(waiting, [])
    assert skipped.card_history == []
    {used, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["e"])
    assert [%{source: nil}] = used.card_history
    assert Shivs.count(used, "p") == 5
    assert TurnStats.get(used, "p").cards_played == 0
    assert TurnStats.get(used, "p").attacks_played == 1
    assert Spire.Reactions.reset_turn(used).card_history == []
  end
end
