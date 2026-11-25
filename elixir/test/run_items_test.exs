defmodule Spire.RunItemsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, CardFilter, Catalog, Effect, Power, Program, Quantity, Relic}
  alias Spire.{RunItemEffect, RunItemHook, RunItems, State, Target}

  defp run(options \\ []) do
    state = State.new(%{"p" => Actor.new(:player, 3, 12)})
    upgraded = Card.new("skill+", q(:energy, 0), :skill, Program.sequence([]))
    base = Card.new("skill", q(:energy, 1), :skill, Program.sequence([]), upgrade: upgraded)
    curse = Card.new("curse", q(:energy, 0), :curse, Program.sequence([]))
    catalog = Catalog.new([base, upgraded], %{"a" => "skill", "b" => "skill"})
    options = Keyword.put_new(options, :decks, %{normal: [base], rare: [base], curse: [curse]})
    RunItems.new(state, "p", catalog, ["a", "b"], options)
  end

  test "equip hooks exhaust their choices before queued later rewards" do
    upgrade = RunItemEffect.new(:upgrade_cards, q(:count, 1), minimum: 1)
    gold = Effect.gain_gold(Target.relative(:self), q(:gold, 4))

    relic =
      Relic.new("sample", Power.new("sample", []),
        consume_on: :equip,
        run_hooks: [RunItemHook.new(:equip, [upgrade, gold])]
      )

    run = RunItems.equip(run(), relic)
    assert RunItems.owned_relics(run) == []
    assert State.actor!(run.state, "p").gold == 0
    assert RunItems.legal_actions(run) == [{:choose_run_cards, ["a"]}, {:choose_run_cards, ["b"]}]
    run = RunItems.step(run, {:choose_run_cards, ["b"]})
    assert Catalog.card!(run.catalog, "b").key == "skill+"
    assert State.actor!(run.state, "p").gold == 4
  end

  test "consumable acquisition modifiers spend only on eligible physical gains" do
    rule = RunItemEffect.new(:upgrade_obtained, q(:count, 1), filter: CardFilter.kind(:skill))

    relic =
      Relic.new("sample", Power.new("sample", []),
        charges: q(:count, 1),
        consume_on: :depletion,
        run_hooks: [RunItemHook.new(:passive, [rule])]
      )

    run = RunItems.equip(run(), relic)
    card = Catalog.card!(run.catalog, "a")
    run = RunItems.obtain_card(run, card)
    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).key == "skill+"
    assert RunItems.owned_relics(run) == []
    run = RunItems.obtain_card(run, card)
    assert Catalog.card!(run.catalog, run.state, List.last(run.deck)).key == "skill"
  end

  test "reward choices reveal only one pack and rotate skipped physical cards" do
    rule = RunItemEffect.new(:normal_packs, q(:count, 2))

    relic =
      Relic.new("sample", Power.new("sample", []),
        consume_on: :equip,
        run_hooks: [RunItemHook.new(:equip, [rule])]
      )

    run = RunItems.equip(run(), relic)
    assert RunItems.legal_actions(run) == [{:claim_run_reward, 0}, :skip_run_reward]
    preview = RunItems.observe(run)
    assert preview.deck_counts.normal == 0
    run = RunItems.step(run, :skip_run_reward)
    assert RunItems.legal_actions(run) == [{:claim_run_reward, 0}, :skip_run_reward]
    run = RunItems.step(run, {:claim_run_reward, 0})
    assert length(run.deck) == 3
    assert RunItems.legal_actions(run) == []
  end

  test "boss relic restrictions and equip effects use shared run and combat state" do
    catalog = Spire.Content.BoardGame.Relics

    for {key, policy} <- [{"BGCoffee Dripper", :block_rest}, {"BGFusion Hammer", :block_smith}] do
      run = RunItems.equip(run(), catalog.fetch!(key))
      assert RunItems.policy?(run, policy)
    end

    marked = RunItems.equip(run(), catalog.fetch!("BGMarkOfPain"))
    assert State.actor!(marked.state, "p").max_hp == 6

    cursed = RunItems.equip(run(), catalog.fetch!("BGCursed Key"))

    assert Enum.map(cursed.deck, &Catalog.card!(cursed.catalog, cursed.state, &1).kind) ==
             [:skill, :skill, :curse]

    for {key, resource} <- [{"BGEctoplasm", :gold}, {"BGSozu", :potions}] do
      run = RunItems.equip(run(), catalog.fetch!(key))
      assert Power.blocks_gain?(run.state, "p", resource)
    end

    for key <- ["BGDiscardedHallwayEvent", "BGDiscardedMerchantEvent", "BGDiscardedOld Coin"] do
      run = run()
      assert RunItems.equip(run, catalog.fetch!(key)) == run
    end
  end

  defp q(unit, count), do: Quantity.literal(unit, count)
end
