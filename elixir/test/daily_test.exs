defmodule Spire.DailyTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, Catalog, Run, RunItems, RunMap, RunRewards, State}
  alias Spire.Content.BoardGame.Cards
  alias Spire.RunMap.Room

  defp run(modifiers, rooms, options \\ []) do
    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike, strike.upgrade], %{"a" => strike.key})
    state = State.new(%{"p" => Actor.new(:player, 12, 12, gold: 4)})
    items = RunItems.new(state, "p", catalog, ["a"])

    rooms =
      Enum.with_index(rooms, fn kind, row ->
        %Room{key: Integer.to_string(row), row: row, kind: kind, token: row > 0}
      end)

    keys = Enum.map(rooms, & &1.key)
    map = RunMap.new(rooms, Enum.zip(keys, tl(keys)), hd(keys))
    Run.board_game(items, %{exordium: map}, :ironclad, [daily: modifiers, seed: 12] ++ options)
  end

  test "Daily dice choose one modifier per table and reproduce the setup" do
    assert run(:roll, [:combat]) == run(:roll, [:combat])
    assert length(Run.observe(run(:roll, [:combat])).daily) == 2
  end

  test "All Star and Cursed acquire physical cards and Uncertain Future conceals tokens" do
    run = run([:all_star, :cursed, :uncertain_future], [:campfire, :treasure])
    cards = Enum.map(run.items.deck, &Catalog.card!(run.items.catalog, run.items.state, &1))
    assert Enum.count(cards, &(is_nil(&1.character) and &1.kind != :curse)) == 5
    assert length(run.items.decks.colorless) == 17
    assert Enum.count(cards, &(&1.kind == :curse)) == 2
    assert [_, %{kind: nil, burning: nil}] = Run.observe(run).map.rooms

    entered =
      run |> Run.step({:enter_room, "0"}) |> Run.step(:rest) |> Run.step({:enter_room, "1"})

    assert [_, %{kind: :treasure, burning: false}] = Run.observe(entered).map.rooms
  end

  test "Night Terrors forbids Rest and Deadly Events waits for the Event reward" do
    run =
      run([:night_terrors, :deadly_events], [:campfire, :event],
        event_decks: %{exordium: ["BGThe Library"]}
      )

    campfire = Run.step(run, {:enter_room, "0"})
    refute :rest in Run.legal_actions(campfire)

    event =
      campfire
      |> Run.step({:smith, "a"})
      |> Run.step({:enter_room, "1"})
      |> Run.step({:event, "read"})

    assert State.actor!(event.items.state, "p").hp == 12
    resolved = Run.step(event, {:item, :skip_run_reward})
    assert State.actor!(resolved.items.state, "p").hp == 10
  end

  test "a Daily colorless starting reward does not unlock that stock at the Merchant" do
    locked = run([:all_star], [:shop]) |> Run.step({:enter_room, "0"})
    unlocked = run([:all_star], [:shop], colorless_unlocked: true) |> Run.step({:enter_room, "0"})
    refute Enum.any?(Run.observe(locked).shop.stock, &(&1.source == :colorless))
    assert Enum.count(Run.observe(unlocked).shop.stock, &(&1.source == :colorless)) == 3
    assert locked.items.decks.colorless |> length() == 17
  end

  test "Prismatic chooses distinct physical origins before combat or Event reveals" do
    run = run([:prismatic_shard], [:event], event_decks: %{exordium: ["BGCursed Tome"]})
    assert Map.has_key?(run.items.relics, "BGPrismaticShard")

    run = run |> Run.step({:enter_room, "0"}) |> Run.step({:event, "curse_and_rare_offer"})
    assert Run.observe(run).event.reward_sources == :rare
    assert run.items.pending == nil
    refute {:event_reward_sources, [:defect, :defect, :silent]} in Run.legal_actions(run)
    run = Run.step(run, {:event_reward_sources, [:defect, :ironclad, :silent]})
    assert Enum.map(run.items.pending.cards, & &1.character) == [:defect, :ironclad, :silent]

    {items, rewards} = RunRewards.encounter(%{run.items | pending: nil}, :combat, :exordium)
    actions = RunRewards.legal_actions(rewards, items, [:prismatic_shard], :ironclad)
    assert {:reveal_reward, :normal, [:defect, :ironclad, :colorless]} in actions
    refute {:reveal_reward, :normal} in actions
  end

  test "Transformed and Vintage replace the corresponding reward icons" do
    items = run([], [:combat]).items
    {_, reward} = RunRewards.encounter(items, :elite, :city, [:transformed])
    assert RunRewards.observe(reward).unrevealed == [:transform]
    {_, reward} = RunRewards.encounter(items, :combat, :city, [:vintage])
    assert RunRewards.observe(reward).unrevealed == [:relic]
    {_, reward} = RunRewards.encounter(items, :elite, :city, [:vintage])
    assert RunRewards.observe(reward).unrevealed == [:upgraded_normal]
  end

  test "Specialized previews five identical cards, and Sealed Deck drafts ten of thirty" do
    preview = run([:specialized], [:campfire])
    assert length(preview.specialized) == 5
    one = hd(preview.specialized)
    assert Enum.uniq(preview.specialized) == [one]
    assert preview.items.deck == ["a"]
    assert Run.step(preview, :finish_daily_preview).specialized == []

    sealed = run([:specialized, :sealed_deck], [:campfire])
    assert length(sealed.items.deck) == 6
    assert length(Run.observe(sealed).draft.cards) == 30
    keys = Enum.map(sealed.draft.stock, fn {_, %Card{key: key}} -> key end)
    assert length(Enum.uniq(keys)) == 30

    finished = Enum.reduce(1..10, sealed, fn _, run -> Run.step(run, {:draft_card, 0}) end)
    assert length(finished.items.deck) == 16
    assert Run.observe(finished).draft == nil
    assert {:enter_room, "0"} in Run.legal_actions(finished)
  end

  test "fixtures can couple Specialized and Sealed Deck chance outcomes" do
    options = [
      specialized_card_key: "BGCleave",
      sealed_rarity_rolls: List.duplicate(:common, 100)
    ]

    run = run([:specialized, :sealed_deck], [:campfire], options)

    without_specialized =
      run([:sealed_deck], [:campfire], sealed_rarity_rolls: options[:sealed_rarity_rolls])

    assert run.draft == without_specialized.draft
    assert run.items.decks == without_specialized.items.decks
    assert run.draft.held == false
    assert run.daily_outcomes == %{specialized_card: nil, sealed_rarities: nil}

    obtained =
      run.items.deck
      |> Enum.drop(1)
      |> Enum.map(&Catalog.card!(run.items.catalog, run.items.state, &1).key)

    assert obtained == List.duplicate("BGCleave", 5)
    assert Spire.Codec.decode_run(Spire.Codec.encode_run(run)) == run
  end
end
