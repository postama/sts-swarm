defmodule Spire.Merchant do
  @moduledoc "One visit's physical stock, prices, transactions and card removal service."
  alias Spire.{Card, Potion, PotionInventory, Power, Quantity, Relic, RunItems, State}

  defstruct stock: [], closing: false, removed: false

  def open(items, options \\ []) do
    {normal, items} = RunItems.reveal_reward_cards(items, :normal, 3)

    {colorless, items} =
      if Keyword.get(options, :colorless, true),
        do: RunItems.reveal_reward_cards(items, :colorless, 3),
        else: {[], items}

    {relics, relic_deck} = draw_relics(Map.get(items.decks, :relic, []), items.relics, [], [], 3)
    {potions, potion_deck} = Enum.split(items.state.potion_deck || [], 3)
    items = %{items | decks: Map.put(items.decks, :relic, relic_deck)}
    items = put_in(items.state.potion_deck, if(items.state.potion_deck, do: potion_deck))

    stock =
      Enum.map(normal ++ colorless, fn {source, card} ->
        price = Map.fetch!(%{common: 2, uncommon: 3, rare: 6}, card.rarity)
        %{source: source, item: card, price: price}
      end) ++
        Enum.with_index(relics, fn relic, index ->
          %{
            source: :relic,
            item: relic,
            price: max(0, price(relic, items) - if(index == 0, do: 1, else: 0))
          }
        end) ++
        Enum.map(potions, fn potion ->
          %{source: :potion, item: potion, price: price(potion, items)}
        end)

    {%__MODULE__{stock: stock}, items}
  end

  def observe(shop, ascension, items \\ nil) do
    %{
      closing: shop.closing,
      removal_price:
        if(not shop.removed and not shop.closing, do: gold(removal_price(ascension))),
      stock:
        Enum.map(shop.stock, fn %{source: source, item: %module{} = item, price: price} ->
          preview = if module == Card, do: RunItems.preview_card(item, items), else: item
          %{source: source, item: module.mechanics(preview), price: gold(price)}
        end)
    }
  end

  def legal_actions(%{closing: true, stock: stock}, _items, _ascension) do
    [:return_shop_stock | Enum.with_index(stock, fn _, index -> {:return_shop_item, index} end)]
  end

  def legal_actions(shop, items, ascension) do
    gold = State.actor!(items.state, items.owner).gold
    inventory = PotionInventory.get(items.state, items.owner)
    potions_allowed = not Power.blocks_gain?(items.state, items.owner, :potions)

    buys =
      for {offer, index} <- Enum.with_index(shop.stock),
          offer.price <= gold,
          RunItems.reward_claimable?(items, offer.item),
          offer.source != :potion or
            (potions_allowed and length(inventory.items) < inventory.limit),
          do: {:buy_shop_item, index}

    removals =
      for copy <- items.deck,
          not shop.removed,
          removal_price(ascension) <= gold,
          RunItems.removable?(items, copy),
          do: {:shop_remove, copy}

    discards =
      if potions_allowed and length(inventory.items) == inventory.limit and
           Enum.any?(shop.stock, &(&1.source == :potion and &1.price <= gold)),
         do: Enum.with_index(inventory.items, fn _, index -> {:discard_shop_potion, index} end),
         else: []

    buys ++ removals ++ discards ++ [:close_shop]
  end

  def step(shop, items, :close_shop, _ascension),
    do: close_if_empty(%{shop | closing: true}, items)

  def step(shop, items, :return_shop_stock, _ascension) do
    {nil, Enum.reduce(shop.stock, items, &return_item(&2, &1))}
  end

  def step(shop, items, {:return_shop_item, index}, _ascension) do
    {offer, stock} = List.pop_at(shop.stock, index)
    close_if_empty(%{shop | stock: stock}, return_item(items, offer))
  end

  def step(shop, items, {:shop_remove, copy}, ascension) do
    {%{shop | removed: true},
     items |> pay(removal_price(ascension)) |> RunItems.remove_card(copy)}
  end

  def step(shop, items, {:discard_shop_potion, index}, _ascension) do
    {state, _} = PotionInventory.discard(items.state, items.owner, index)
    {shop, %{items | state: state}}
  end

  def step(shop, items, {:buy_shop_item, index}, _ascension) do
    {%{item: item, price: price}, stock} = List.pop_at(shop.stock, index)
    items = items |> pay(price) |> acquire(item)
    {%{shop | stock: stock}, items}
  end

  defp acquire(items, %Card{} = card), do: RunItems.obtain_card(items, card)
  defp acquire(items, %Relic{} = relic), do: RunItems.equip(items, relic, :relic)

  defp acquire(items, %Potion{} = potion) do
    {:ok, state} = PotionInventory.gain(items.state, items.owner, potion)
    %{items | state: state}
  end

  defp return_item(items, %{source: :potion, item: potion}),
    do: %{items | state: PotionInventory.return_to_deck(items.state, potion)}

  defp return_item(items, %{source: source, item: item}),
    do: RunItems.return_reward_cards(items, [{source, item}])

  defp price(item, items), do: Quantity.evaluate(item.price, items.state)
  defp gold(price), do: Quantity.mechanics(Quantity.literal(:gold, price))
  defp removal_price(level) when level >= 8, do: 4
  defp removal_price(_level), do: 3

  defp pay(items, price) do
    actor = State.actor!(items.state, items.owner)

    %{
      items
      | state: State.put_actor(items.state, items.owner, %{actor | gold: actor.gold - price})
    }
  end

  defp close_if_empty(%{stock: []}, items), do: {nil, items}
  defp close_if_empty(shop, items), do: {shop, items}

  defp draw_relics(deck, _unavailable, found, skipped, 0),
    do: {Enum.reverse(found), deck ++ Enum.reverse(skipped)}

  defp draw_relics([], _unavailable, found, skipped, _needed),
    do: {Enum.reverse(found), Enum.reverse(skipped)}

  defp draw_relics([relic | deck], unavailable, found, skipped, needed) do
    if Map.has_key?(unavailable, relic.key) or RunItems.redraw_for_purchase?(relic) do
      draw_relics(deck, unavailable, found, [relic | skipped], needed)
    else
      draw_relics(
        deck,
        Map.put(unavailable, relic.key, true),
        [relic | found],
        skipped,
        needed - 1
      )
    end
  end
end
