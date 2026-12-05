defmodule SpireML.Strategic.Policy do
  @moduledoc "Public run baselines and seeded policy sampling."
  alias Spire.RNG

  def choose(:random, frame, rng) do
    probability = 1 / length(frame.actions)
    draw(List.duplicate(probability, length(frame.actions)), rng)
  end

  def choose(:heuristic, frame, rng) do
    {index, rng} = best(heuristic(frame), rng)
    {index, 1.0, rng}
  end

  def choose({:sample, predict}, frame, rng), do: draw(predict.(frame).policy, rng)

  def choose({:greedy, predict}, frame, rng) do
    {index, rng} = best(predict.(frame).policy, rng)
    {index, 1.0, rng}
  end

  def sample(weights, rng) do
    {number, rng} = RNG.random(rng)
    {weighted_index(weights, number, 0), rng}
  end

  defp draw(weights, rng) do
    {index, rng} = sample(weights, rng)
    {index, Enum.fetch!(weights, index), rng}
  end

  defp weighted_index([_], _draw, index), do: index
  defp weighted_index([p | _], draw, index) when draw < p, do: index
  defp weighted_index([p | rest], draw, index), do: weighted_index(rest, draw - p, index + 1)

  defp best(scores, rng) do
    top = Enum.max(scores)
    ties = for {score, index} <- Enum.with_index(scores), score == top, do: index
    {draw, rng} = RNG.random(rng)
    {Enum.fetch!(ties, trunc(draw * length(ties))), rng}
  end

  defp heuristic(frame) do
    observation = frame.observation

    {player, actor} =
      Enum.find(observation.items.state.actors, fn {_, a} -> a.role == :player end)

    Enum.zip_with(frame.actions, frame.previews, fn action, preview ->
      delta = preview.actors[player].delta

      if preview.phase.after == :lost do
        -100.0
      else
        score(action, observation, actor) + 0.8 * delta.hp + 0.2 * delta.max_hp + 0.2 * delta.gold
      end
    end)
  end

  defp score(:rest, _o, %{hp: hp, max_hp: max_hp}), do: if(max_hp - hp >= 3, do: 7, else: -1)
  defp score({:smith, _}, _o, _actor), do: 6

  defp score({:enter_room, room}, o, _actor) do
    destination = Enum.find(o.map.rooms.items, &(&1.key == room))

    case destination do
      %{kind: kind} when kind in [:treasure, :campfire] -> 6
      %{kind: kind} when kind in [:event, :shop, :boss] -> 4
      %{kind: :elite} -> -3
      %{token_back: :light} -> 3
      _ -> 1
    end
  end

  defp score({:claim_reward, :gold}, _o, _actor), do: 11
  defp score({:reveal_reward, _}, _o, _actor), do: 10
  defp score({:claim_bonus_potion, _}, _o, _actor), do: 8

  defp score({:claim_reward, kind, {:claim_run_reward, index}}, o, _actor),
    do: reward_score(o.rewards.revealed[kind], index, o)

  defp score({:claim_reward, _kind, _selection}, _o, _actor), do: 5

  defp score({:item, {:claim_run_reward, index}}, o, _actor),
    do: reward_score(o.items.pending, index, o)

  defp score({:item, {:choose_run_cards, copies}}, _, _), do: 2 + length(copies)

  defp score({:item, {kind, _}}, _, _)
       when kind in [:claim_potion_offer, :reveal_encounter_reward], do: 8

  defp score({:item, :claim_gold}, _, _), do: 8

  defp score({:shop, {:buy_shop_item, index}}, o, _actor) do
    offer = Enum.fetch!(o.shop.stock.items, index)

    case offer.source do
      :relic -> 10
      :potion -> 4
      _ -> card_score(offer.item, o) - 2
    end
  end

  defp score({:shop, :return_shop_stock}, _, _), do: 5
  defp score({:shop, :close_shop}, _, _), do: 2

  defp score({:shop, {:shop_remove, copy}}, o, _) do
    curse? = Enum.any?(o.items.deck.items, &match?({^copy, %{kind: :curse}}, &1))
    if curse?, do: 12, else: -1
  end

  defp score({:item, {:use_potion, _}}, _, _), do: -1
  defp score({:activate_relic, _}, _, _), do: -2
  defp score({:skip_reward, _}, _, _), do: 1
  defp score(_, _, _), do: 0

  defp reward_score(%{kind: kind}, _index, _o) when kind in [:relic, :boss], do: 9
  defp reward_score(offer, index, o), do: card_score(Enum.fetch!(offer.cards.items, index), o)

  defp card_score(card, observation) do
    size = MapSet.size(observation.items.deck.items)
    if(card.kind == :attack, do: 5, else: 4) - max(0, size - 14)
  end
end
