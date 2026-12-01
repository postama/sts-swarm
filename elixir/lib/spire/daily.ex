defmodule Spire.Daily do
  @moduledoc "The two Daily Climb modifier tables and their starting rules."
  alias Spire.{Card, Quantity, RNG, RunEventDefinition, RunItems}
  import RunEventDefinition, only: [rule: 2, rule: 3]

  @starting [:all_star, :shiny, :heirloom, :transformed, :vintage, :prismatic_shard]
  @additional [:terminal, :insanity, :uncertain_future, :cursed, :deadly_events, :night_terrors]

  def modifiers, do: @starting ++ @additional ++ [:specialized, :sealed_deck]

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

  def start_variants(items, modifiers, rng) do
    {items, specialized, rng} = specialized(items, modifiers, rng)
    {items, draft, rng} = sealed(items, modifiers, rng)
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
      {nil, RunItems.return_reward_cards(items, stock)}
    else
      {%{draft | stock: stock, remaining: draft.remaining - 1}, items}
    end
  end

  defp specialized(items, modifiers, rng) do
    if :specialized in modifiers do
      candidates = pool(items) |> Enum.uniq_by(fn {_source, card} -> card.key end)
      {value, rng} = RNG.random(rng)

      case Enum.at(candidates, trunc(value * length(candidates))) do
        nil ->
          raise ArgumentError, "Specialized requires a populated card rewards deck"

        {_, card} ->
          copies = List.duplicate(card, 5)

          if :sealed_deck in modifiers,
            do: {Enum.reduce(copies, items, &RunItems.obtain_card(&2, &1)), [], rng},
            else: {items, copies, rng}
      end
    else
      {items, [], rng}
    end
  end

  defp sealed(items, modifiers, rng) do
    if :sealed_deck in modifiers do
      candidates = pool(items) |> Enum.uniq_by(fn {_source, card} -> card.key end)
      if length(candidates) < 30, do: raise(ArgumentError, "Sealed Deck requires 30 unique cards")
      {shuffled, rng} = RNG.shuffle(rng, candidates)
      stock = Enum.take(shuffled, 30)

      decks =
        Enum.reduce(stock, items.decks, fn {source, card}, decks ->
          Map.update!(decks, source, &List.delete(&1, card))
        end)

      {%{items | decks: decks}, %{stock: stock, remaining: 10}, rng}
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
