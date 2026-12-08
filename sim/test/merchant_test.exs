defmodule Spire.MerchantTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Merchant, PotionInventory, RunDecks, RunItems, State}
  alias Spire.Content.BoardGame.{Cards, Relics}

  test "Merchant discounts the first stocked relic and enforces one eligible removal" do
    old_coin = Relics.fetch!("BGOld Coin")
    pillow = Relics.fetch!("BGRegal Pillow")
    card = Cards.fetch!("BGAnger")
    rare = Cards.fetch!("BGFeed")
    state = State.new(%{"p" => Actor.new(:player, 12, 12, gold: 12)})
    catalog = Catalog.new([card], %{"a" => card.key, "b" => card.key})

    items =
      RunItems.new(state, "p", catalog, ["a", "b"],
        bottled: ["b"],
        decks: %{normal: [:golden_ticket, card], rare: [rare], relic: [old_coin, pillow]}
      )

    {shop, items} = Merchant.open(items)
    assert Enum.map(shop.stock, &{&1.source, &1.price}) == [{:rare, 6}, {:normal, 2}, {:relic, 5}]
    assert {:shop_remove, "a"} in Merchant.legal_actions(shop, items, 8)
    refute {:shop_remove, "b"} in Merchant.legal_actions(shop, items, 8)

    {shop, items} = Merchant.step(shop, items, {:shop_remove, "a"}, 8)
    assert State.actor!(items.state, "p").gold == 8
    {shop, items} = Merchant.step(shop, items, {:buy_shop_item, 0}, 8)
    assert State.actor!(items.state, "p").gold == 2
    assert items.decks.rare == []
    {shop, items} = Merchant.step(shop, items, :close_shop, 8)
    {nil, items} = Merchant.step(shop, items, :return_shop_stock, 8)
    assert items.decks.normal == [:golden_ticket, card]
    assert items.decks.relic == [old_coin, pillow]
  end

  test "unavailable and redraw relics stay in the physical deck after restocking" do
    coin = Relics.fetch!("BGOld Coin")
    anchor = Relics.fetch!("BGAnchor")
    pillow = Relics.fetch!("BGRegal Pillow")
    vial = Relics.fetch!("BGBlood Vial")
    stone = Relics.fetch!("BGOddly Smooth Stone")
    tail = Relics.fetch!("BGAkabeko")
    state = State.new(%{"p" => Actor.new(:player, 12, 12, gold: 12)})

    items =
      RunItems.new(state, "p", Catalog.new([], %{}), [],
        decks: %{relic: [anchor, coin, pillow, pillow, vial, stone, tail]}
      )
      |> RunItems.equip(anchor)

    {shop, items} = Merchant.open(items)
    assert Enum.map(shop.stock, & &1.item) == [pillow, vial, stone]
    assert items.decks.relic == [tail, anchor, coin, pillow]
    assert hd(shop.stock).price == 5
    assert {:buy_shop_item, 0} in Merchant.legal_actions(shop, items, 0)
    refute {:buy_shop_item, 0} in Merchant.legal_actions(shop, RunItems.equip(items, pillow), 0)

    {shop, items} = Merchant.step(shop, items, {:buy_shop_item, 0}, 0)
    {shop, items} = Merchant.step(shop, items, :close_shop, 0)
    {nil, items} = Merchant.step(shop, items, :return_shop_stock, 0)
    assert items.decks.relic == [tail, anchor, coin, pillow, vial, stone]

    {shop, items} = Merchant.open(%{items | decks: %{relic: [anchor, coin, pillow]}})
    assert shop.stock == []
    assert items.decks.relic == [anchor, coin, pillow]
  end

  test "seeded physical decks all provide purchasable stock as legal typed offers" do
    for character <- [:ironclad, :silent, :defect, :watcher], seed <- 0..30 do
      {decks, potions} = RunDecks.deal(character, seed, colorless_unlocked: true)
      state = State.new(%{"p" => Actor.new(:player, 12, 12)}) |> PotionInventory.put_deck(potions)
      items = RunItems.new(state, "p", Catalog.new([], %{}), [], decks: decks)
      {shop, _items} = Merchant.open(items)
      assert length(shop.stock) == 12
      assert Enum.all?(shop.stock, &(&1.price >= 0))
    end
  end
end
