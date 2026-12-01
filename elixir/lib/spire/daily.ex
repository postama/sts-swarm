defmodule Spire.Daily do
  @moduledoc "The two Daily Climb modifier tables and their starting rules."
  alias Spire.{Card, Quantity, RNG, RunEventDefinition, RunItems}
  alias Spire.Content.BoardGame.Cards
  import RunEventDefinition, only: [rule: 2, rule: 3]

  @starting [:all_star, :shiny, :heirloom, :transformed, :vintage, :prismatic_shard]
  @additional [:terminal, :insanity, :uncertain_future, :cursed, :deadly_events, :night_terrors]

  def modifiers, do: @starting ++ @additional ++ [:specialized, :sealed_deck]

  def outcomes!(modifiers, options) do
    key = Keyword.get(options, :specialized_card_key)
    rarities = Keyword.get(options, :sealed_rarity_rolls)

    unless (is_nil(key) or (is_binary(key) and :specialized in modifiers)) and
             (is_nil(rarities) or
                (is_list(rarities) and :sealed_deck in modifiers and
                   Enum.all?(rarities, &(&1 in [:common, :uncommon, :rare])))),
           do: raise(ArgumentError, "invalid captured Daily modifier outcomes")

    %{specialized_card: key, sealed_rarities: rarities}
  end

  def select(:roll, rng) do
    {first, rng} = RNG.random(rng)
    {second, rng} = RNG.random(rng)

    {Enum.sort([Enum.at(@starting, trunc(first * 6)), Enum.at(@additional, trunc(second * 6))]),
     rng}
  end

  def select(selected, rng) when is_list(selected) do
    unless selected -- modifiers() == [] and
             not (:transformed in selected and :vintage in selected),
           do:
             raise(
               ArgumentError,
               "invalid Daily modifiers or incompatible card icon replacements"
             )

    {Enum.sort(selected), rng}
  end

  def starting_rules(modifiers) do
    Enum.flat_map(modifiers, fn
      :all_star -> [rule(:gain_colorless, 5)]
      :shiny -> [rule(:gain_rare, 5)]
      :heirloom -> [rule(:gain_boss, 1)]
      :cursed -> [rule(:gain_curses, 2)]
      :prismatic_shard -> [rule(:equip, 1, relic: "BGPrismaticShard")]
      _ -> []
    end)
  end

  def start_variants(items, modifiers, rng, outcomes) do
    {items, specialized, rng} = specialized(items, modifiers, rng, outcomes.specialized_card)
    {items, draft, rng} = sealed(items, modifiers, rng, outcomes.sealed_rarities)
    {items, specialized, draft, rng}
  end

  def observe_draft(nil), do: nil

  def observe_draft(draft) do
    %{
      remaining: Quantity.mechanics(Quantity.literal(:count, draft.remaining)),
      cards: for({source, card} <- draft.stock, do: %{source: source, card: Card.mechanics(card)})
    }
  end

  def pick(draft, items, index) do
    {{_source, card}, stock} = List.pop_at(draft.stock, index)
    items = RunItems.obtain_card(items, card)

    if draft.remaining == 1 do
      {nil, if(draft.held, do: RunItems.return_reward_cards(items, stock), else: items)}
    else
      {%{draft | stock: stock, remaining: draft.remaining - 1}, items}
    end
  end

  defp specialized(items, modifiers, rng, outcome) do
    if :specialized in modifiers do
      {card, rng} = specialized_draw(items, rng, outcome)
      copies = List.duplicate(card, 5)

      if :sealed_deck in modifiers,
        do: {Enum.reduce(copies, items, &RunItems.obtain_card(&2, &1)), [], rng},
        else: {items, copies, rng}
    else
      {items, [], rng}
    end
  end

  defp specialized_draw(_items, rng, key) when is_binary(key), do: {Cards.fetch!(key), rng}

  defp specialized_draw(items, rng, nil) do
    candidates = pool(items) |> Enum.uniq_by(fn {_source, card} -> card.key end)
    {value, rng} = RNG.random(rng)

    case Enum.at(candidates, trunc(value * length(candidates))) do
      {_, card} -> {card, rng}
      nil -> raise ArgumentError, "Specialized requires a populated card rewards deck"
    end
  end

  defp sealed(items, _modifiers, rng, rarities) when is_list(rarities) do
    {items, stock, _seen} =
      Enum.reduce_while(rarities, {items, [], MapSet.new()}, fn rarity, {items, stock, seen} ->
        source = if rarity == :rare, do: :rare, else: :normal
        {drawn, items} = RunItems.reveal_reward_cards(items, source, 1)
        items = RunItems.return_reward_cards(items, drawn)

        {stock, seen} =
          case drawn do
            [{_source, card} = offer] ->
              if MapSet.member?(seen, card.key),
                do: {stock, seen},
                else: {[offer | stock], MapSet.put(seen, card.key)}

            [] ->
              {stock, seen}
          end

        if MapSet.size(seen) == 30,
          do: {:halt, {items, stock, seen}},
          else: {:cont, {items, stock, seen}}
      end)

    unless length(stock) == 30,
      do: raise(ArgumentError, "Sealed Deck outcomes must reveal 30 unique cards")

    {items, %{stock: Enum.reverse(stock), remaining: 10, held: false}, rng}
  end

  defp sealed(items, modifiers, rng, nil) do
    if :sealed_deck in modifiers do
      candidates = pool(items) |> Enum.uniq_by(fn {_source, card} -> card.key end)
      if length(candidates) < 30, do: raise(ArgumentError, "Sealed Deck requires 30 unique cards")
      {shuffled, rng} = RNG.shuffle(rng, candidates)
      stock = Enum.take(shuffled, 30)

      decks =
        Enum.reduce(stock, items.decks, fn {source, card}, decks ->
          Map.update!(decks, source, &List.delete(&1, card))
        end)

      {%{items | decks: decks}, %{stock: stock, remaining: 10, held: true}, rng}
    else
      {items, nil, rng}
    end
  end

  defp pool(items) do
    for source <- [:normal, :rare],
        %Card{} = card <- Map.get(items.decks, source, []),
        do: {source, card}
  end
end
