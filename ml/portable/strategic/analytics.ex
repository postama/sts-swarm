defmodule SpireML.Strategic.Analytics do
  @moduledoc false

  alias Spire.{Card, Catalog, RunMap}
  alias Spire.Content.BoardGame.Cards

  @base_keys Map.new(
               for %Card{key: key, upgrade: %Card{key: upgrade}} <- Cards.definitions(),
                   do: {upgrade, key}
             )

  def start(run) do
    %{cards: %{}, elites: [0, 0], killed_by: nil}
    |> count_offers(run.items.pending)
    |> count_shop([], shop_stock(run.shop))
    |> count_rewards(%{}, run.rewards.revealed)
  end

  def record(analytics, run, action, next) do
    analytics =
      analytics
      |> count_rewards(run.rewards.revealed, next.rewards.revealed)
      |> count_choice(run, action)
      |> count_upgrades(run.items, next.items)

    analytics =
      if run.items.pending != next.items.pending,
        do: count_offers(analytics, next.items.pending),
        else: analytics

    analytics =
      if next.shop != run.shop,
        do: count_shop(analytics, shop_stock(run.shop), shop_stock(next.shop)),
        else: analytics

    analytics = count_elite(analytics, run, action, next)

    case {next.phase, run.active_encounter, run.combat, run.event} do
      {:lost, {_, key}, _, _} -> %{analytics | killed_by: key}
      {:lost, nil, nil, %{definition: %{key: key}}} -> %{analytics | killed_by: key}
      _ -> analytics
    end
  end

  def finish(analytics, run, initial_relics, mix) do
    Map.merge(analytics, %{
      character: if(run.character, do: Atom.to_string(run.character)),
      relics: run.items.relic_history |> MapSet.difference(initial_relics) |> Enum.sort(),
      campfire: counts(mix, :rests, :smiths),
      shops: counts(mix, :shop_buys, :shop_removals)
    })
  end

  defp counts(mix, first, second), do: [Map.get(mix, first, 0), Map.get(mix, second, 0)]

  defp count_rewards(analytics, rewards, rewards), do: analytics

  defp count_rewards(analytics, before, next) do
    Enum.reduce(next, analytics, fn {kind, offer}, acc ->
      if before[kind] == offer, do: acc, else: count_offers(acc, offer)
    end)
  end

  defp shop_stock(nil), do: []
  defp shop_stock(shop), do: shop.stock

  defp count_shop(analytics, before, next) do
    Enum.reduce(next -- before, analytics, fn %{item: item}, acc -> count_card(acc, item, 0) end)
  end

  defp count_offers(analytics, %{cards: cards}),
    do: Enum.reduce(cards, analytics, &count_card(&2, &1, 0))

  defp count_offers(analytics, _offer), do: analytics

  defp count_choice(analytics, run, {:claim_reward, kind, {:claim_run_reward, index}}),
    do: count_card(analytics, Enum.fetch!(run.rewards.revealed[kind].cards, index), 1)

  defp count_choice(analytics, run, {layer, {:claim_run_reward, index}})
       when layer in [:item, :combat_item],
       do: count_card(analytics, Enum.fetch!(run.items.pending.cards, index), 1)

  defp count_choice(analytics, run, {:shop, {:buy_shop_item, index}}),
    do: count_card(analytics, Enum.fetch!(run.shop.stock, index).item, 1)

  defp count_choice(analytics, _run, _action), do: analytics

  defp count_upgrades(
         analytics,
         %{catalog: %{copies: copies}, state: %{card_instances: instances}},
         %{catalog: %{copies: copies}, state: %{card_instances: instances}}
       ),
       do: analytics

  defp count_upgrades(analytics, before, next) do
    next_deck = MapSet.new(next.deck)

    Enum.reduce(before.deck, analytics, fn copy, acc ->
      card = Catalog.card!(before.catalog, before.state, copy)

      if card.upgrade && MapSet.member?(next_deck, copy) &&
           Catalog.card!(next.catalog, next.state, copy) == card.upgrade,
         do: count_card(acc, card, 2),
         else: acc
    end)
  end

  defp count_card(analytics, %Card{key: key}, index) do
    base = Map.get(@base_keys, key, key)

    update_in(analytics.cards, fn cards ->
      Map.update(cards, base, List.replace_at([0, 0, 0], index, 1), fn counts ->
        List.update_at(counts, index, &(&1 + 1))
      end)
    end)
  end

  defp count_card(analytics, _item, _index), do: analytics

  defp count_elite(analytics, run, action, next) do
    [entered, won] = analytics.elites

    cond do
      next.phase == :encounter and next.floor > run.floor and elite_room?(next) ->
        %{analytics | elites: [entered + 1, won]}

      action == :begin_combat and match?({:elite, _}, next.active_encounter) and
          not elite_room?(next) ->
        %{analytics | elites: [entered + 1, won]}

      action == :finish_combat and match?({:elite, _}, run.active_encounter) and
          next.phase != :lost ->
        %{analytics | elites: [entered, won + 1]}

      true ->
        analytics
    end
  end

  defp elite_room?(run), do: RunMap.room!(run.maps[run.region], run.position).kind == :elite
end
