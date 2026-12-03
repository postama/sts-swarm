defmodule Spire.RunEvent do
  @moduledoc "Resumes ordered Event effects after item, card and die decisions."
  alias Spire.{
    Card,
    CardFilter,
    Catalog,
    Effect,
    PotionInventory,
    PotionReward,
    Quantity,
    RNG,
    RunItemEffect,
    RunItems,
    State
  }

  alias Spire.Content.BoardGame.Relics
  alias Spire.RunEventDefinition, as: Definition

  @enforce_keys [:definition]
  defstruct [
    :definition,
    :option,
    :roll,
    :revealed_relic,
    :hidden_relic,
    :payment,
    :payment_rarity,
    :skip_option,
    :pending_curse,
    :reward_sources,
    available_encounters: [:combat, :elite],
    modifiers: [],
    stage: "intro",
    effects: [],
    revealed_cards: []
  ]

  def script(key, effects) do
    option = Definition.option("resolve", effects)
    %__MODULE__{definition: Definition.new(key, [option]), option: option, effects: effects}
  end

  def reveal(definition, items, rng, skip_option \\ nil) do
    {cards, rng} =
      if definition.reveal_cards > 0, do: RNG.shuffle(rng, items.deck), else: {[], rng}

    {relics, rng} =
      if definition.select_relic,
        do: RNG.shuffle(rng, Enum.filter(items.order, &RunItems.payable_relic?(items, &1))),
        else: {[], rng}

    {%__MODULE__{
       definition: definition,
       revealed_cards: Enum.take(cards, definition.reveal_cards),
       revealed_relic: if(definition.select_relic == :visible, do: List.first(relics)),
       hidden_relic: if(definition.select_relic == :hidden, do: List.first(relics)),
       skip_option: skip_option
     }, rng}
  end

  def observe(event, items, character) do
    %{
      key: event.definition.key,
      stage: event.stage,
      revealed_relic: event.revealed_relic,
      revealed_cards: event.revealed_cards,
      drawn_curse: if(event.pending_curse, do: Card.mechanics(event.pending_curse)),
      reward_sources: event.reward_sources,
      options:
        if(is_nil(event.option),
          do: Enum.map(visible_options(event, items, character), &Definition.observe_option/1),
          else: []
        )
    }
  end

  defp visible_options(%{definition: %{key: "neow", options: options}}, _items, _character),
    do: options

  defp visible_options(event, items, character), do: options(event, items, character)

  def actions(%{reward_sources: kind}, items, character) when kind in [:normal, :rare] do
    selections = RunItems.mixed_sources(items, kind, character)
    Enum.map(selections, &{:event_reward_sources, &1}) ++ [{:event_reward_sources, :skip}]
  end

  def actions(event, items, character) do
    if event.option do
      []
    else
      event
      |> options(items, character)
      |> Enum.flat_map(fn option ->
        case payments(event, option, items) do
          nil -> [{:event, option.key}]
          payments -> Enum.map(payments, &{:event, option.key, &1})
        end
      end)
    end
  end

  def choose(event, key, payment \\ nil) do
    option = Enum.find(event.definition.options, &(&1.key == key and &1.stage == event.stage))
    %{event | option: option, effects: option.effects, payment: payment, payment_rarity: nil}
  end

  def choose_sources(event, items, _character, :skip), do: {%{event | reward_sources: nil}, items}

  def choose_sources(event, items, character, sources) do
    items = RunItems.open_mixed_offer(items, event.reward_sources, character, sources)
    {%{event | reward_sources: nil}, items}
  end

  def advance(event, items, rng) do
    cond do
      not RunItems.settled?(items) or not is_nil(event.reward_sources) ->
        {:waiting, event, items, rng}

      is_nil(event.option) ->
        {:waiting, event, items, rng}

      State.actor!(items.state, items.owner).hp == 0 ->
        {:done, event, items, rng}

      event.effects != [] ->
        [rule | rest] = event.effects
        {event, items, rng} = apply_rule(%{event | effects: rest}, rule, items, rng)
        advance(event, items, rng)

      event.option.next_stage ->
        {:waiting, %{event | option: nil, stage: event.option.next_stage}, items, rng}

      true ->
        {:done, event, items, rng}
    end
  end

  defp options(%{stage: nil}, _items, _character), do: []

  defp options(event, items, character) do
    inventory = PotionInventory.get(items.state, items.owner)
    removals = Enum.filter(items.deck, &RunItems.removable?(items, &1))
    transforms = Enum.count(removals, &RunItems.transformable?(items, &1))
    upgrades = Enum.count(items.deck, &card(items, &1).upgrade)
    relics = Enum.count(items.order, &RunItems.payable_relic?(items, &1))
    actor = State.actor!(items.state, items.owner)
    die = items.state.die

    for option <- event.definition.options,
        option.stage == event.stage,
        is_nil(event.skip_option) or option.key == event.skip_option,
        is_nil(option.required_relic) or Map.has_key?(items.relics, option.required_relic),
        is_nil(option.required_potion) or
          Enum.any?(inventory.items, &(&1.key == option.required_potion)),
        is_nil(option.excluded_character) or option.excluded_character != character,
        option.encounter not in [:combat, :elite] or
          option.encounter in event.available_encounters,
        is_nil(option.die_success) or option.die_success == success?(event, items),
        option.die_faces == [] or die.face in option.die_faces,
        is_nil(option.revealed_card_slot) or
          Enum.at(event.revealed_cards, option.revealed_card_slot) in removals,
        not option.no_removable_revealed or Enum.all?(event.revealed_cards, &(&1 not in removals)),
        option.min_gold <= actor.gold,
        option.min_potions <= length(inventory.items),
        option.min_relics <= relics,
        option.min_cards <= length(items.deck),
        option.min_upgrades <= upgrades,
        option.min_transforms <= min(transforms, RunItems.transform_capacity(items)),
        payable_services?(event, option, items, removals, upgrades),
        payments(event, option, items) != [],
        do: option
  end

  defp payable_services?(event, option, items, removals, upgrades) do
    # Choices that sell a service or require a card as payment stay disabled if
    # the service or payment cannot actually be completed.
    Enum.all?(option.effects, fn rule ->
      amount = Quantity.evaluate(rule.amount, items.state)

      case rule.op do
        :take_revealed_relic ->
          RunItems.payable_relic?(items, event.revealed_relic)

        :take_hidden_relic ->
          RunItems.payable_relic?(items, event.hidden_relic)

        :upgrade_cards when option.min_gold > 0 ->
          upgrades >= amount

        :remove_cards when option.min_gold > 0 or rule.rarities != [] ->
          Enum.count(removals, &(rule.rarities == [] or card(items, &1).rarity in rule.rarities)) >=
            amount

        :transform_cards ->
          count = min(Enum.count(removals, &RunItems.transformable?(items, &1)), amount)
          count <= RunItems.transform_capacity(items)

        :gain_normal ->
          amount <= RunItems.transform_capacity(items)

        _ ->
          true
      end
    end)
  end

  defp payments(event, option, items) do
    cond do
      Enum.any?(option.effects, &(&1.op in [:pay_relic, :trade_relic])) ->
        for key <- items.order, RunItems.payable_relic?(items, key), do: {:relic, key}

      Enum.any?(option.effects, &(&1.op == :pay_potion)) ->
        for {potion, index} <-
              Enum.with_index(PotionInventory.get(items.state, items.owner).items),
            is_nil(option.required_potion) or potion.key == option.required_potion,
            do: {:potion, index}

      Enum.any?(option.effects, &(&1.card_rarity != nil)) or remove_and_upgrade?(option) ->
        for copy <- items.deck,
            RunItems.removable?(items, copy),
            not remove_and_upgrade?(option) or can_upgrade_after?(items, copy),
            do: {:card, copy}

      Enum.any?(option.effects, &(&1.op == :remove_revealed)) ->
        case Enum.at(event.revealed_cards, option.revealed_card_slot) do
          nil -> []
          _ -> nil
        end

      true ->
        nil
    end
  end

  defp remove_and_upgrade?(option) do
    ops = Enum.map(option.effects, & &1.op)
    :remove_cards in ops and :upgrade_cards in ops
  end

  defp can_upgrade_after?(items, copy),
    do: Enum.any?(items.deck, &(&1 != copy and not is_nil(card(items, &1).upgrade)))

  defp success?(event, items) do
    case items.state.die do
      %{locked: true, face: face} when not is_nil(event.roll) -> face >= event.roll
      _ -> nil
    end
  end

  defp apply_rule(event, rule, items, rng) do
    rarity =
      event.payment_rarity ||
        case event.payment do
          {:card, copy} -> rarity(card(items, copy))
          _ -> nil
        end

    if (is_nil(rule.card_rarity) or rule.card_rarity == rarity) and
         (is_nil(rule.die_success) or rule.die_success == success?(event, items)) do
      amount = Quantity.evaluate(rule.amount, items.state)
      resolve(%{event | payment_rarity: rarity}, rule, amount, items, rng)
    else
      {event, items, rng}
    end
  end

  defp resolve(event, %{op: op} = rule, amount, items, rng)
       when op in [
              :damage,
              :heal,
              :lose_hp,
              :gain_gold,
              :lose_gold,
              :lose_all_gold,
              :heal_full,
              :gain_max_hp,
              :lose_max_hp
            ] do
    actor = State.actor!(items.state, items.owner)
    owner = items.owner

    effect =
      case op do
        :heal_full ->
          Effect.heal(owner, Quantity.literal(:hp, actor.max_hp))

        :lose_all_gold ->
          Effect.lose_gold(owner, Quantity.literal(:gold, actor.gold))

        op when op in [:gain_max_hp, :lose_max_hp] ->
          new_max =
            if op == :gain_max_hp, do: actor.max_hp + amount, else: max(1, actor.max_hp - amount)

          RunItemEffect.new(:set_max_hp, Quantity.literal(:hp, new_max))

        _ ->
          apply(Effect, op, [owner, rule.amount])
      end

    effects = if op == :gain_max_hp, do: [effect, Effect.heal(owner, rule.amount)], else: [effect]
    {event, RunItems.resolve_effects(items, effects), rng}
  end

  defp resolve(event, %{op: :roll}, threshold, items, rng),
    do: {%{event | roll: threshold}, RunItems.roll_event_die(items), rng}

  defp resolve(event, %{op: :quick_roll}, _, items, rng) do
    rule = Definition.rule(:quick_face, 0)
    {%{event | effects: [rule | event.effects]}, RunItems.roll_event_die(items), rng}
  end

  defp resolve(event, %{op: :quick_face}, _, items, rng),
    do:
      {%{event | effects: Spire.QuickStart.face(items.state.die.face) ++ event.effects}, items,
       rng}

  defp resolve(event, %{op: :gain_potions, amount: amount}, _, items, rng),
    do: {event, RunItems.resolve_effects(items, [PotionReward.new(items.owner, amount)]), rng}

  defp resolve(event, %{op: :equip, relic: key}, _, items, rng) do
    items =
      if Map.has_key?(items.relics, key),
        do: items,
        else: RunItems.equip(items, Relics.fetch!(key))

    {event, items, rng}
  end

  defp resolve(event, %{op: :draw_curse}, _, items, rng) do
    case {RunItems.policy?(items, :block_curses), Map.get(items.decks, :curse, [])} do
      {false, [card | rest]} ->
        {%{event | pending_curse: card}, put_in(items.decks[:curse], rest), rng}

      _ ->
        {event, items, rng}
    end
  end

  defp resolve(event, %{op: :apply_drawn_curse}, _, items, rng) do
    items =
      if event.pending_curse, do: RunItems.obtain_card(items, event.pending_curse), else: items

    {%{event | pending_curse: nil}, items, rng}
  end

  defp resolve(event, %{op: :second_curse}, _, items, rng) do
    deck = Map.get(items.decks, :curse, [])

    case {deck, RunItems.policy?(items, :block_curses)} do
      {[first, second | rest], false} ->
        items = put_in(items.decks[:curse], rest ++ [first])
        {event, RunItems.obtain_card(items, second), rng}

      _ ->
        {event, items, rng}
    end
  end

  defp resolve(event, %{op: :gain_boss}, count, items, rng),
    do: {event, RunItems.gain_rewards(items, :boss, count), rng}

  defp resolve(event, %{op: op}, count, items, rng)
       when op in [:gain_normal, :gain_rare, :gain_colorless] do
    kind = %{gain_normal: :normal, gain_rare: :rare, gain_colorless: :colorless}[op]
    {event, RunItems.gain_rewards(items, kind, count), rng}
  end

  defp resolve(event, %{op: op, character: character}, size, items, rng)
       when op in [:normal_offer, :rare_offer] do
    kind = if op == :normal_offer, do: :normal, else: :rare

    if kind == :rare and :prismatic_shard in event.modifiers,
      do: {%{event | reward_sources: :rare}, items, rng},
      else: {event, RunItems.open_card_offer(items, kind, size, character), rng}
  end

  defp resolve(event, %{op: :normal_packs} = rule, packs, items, rng) do
    cond do
      :transformed in event.modifiers ->
        effects =
          List.duplicate(RunItemEffect.new(:transform_cards, Quantity.literal(:count, 1)), packs)

        {event, RunItems.resolve_effects(items, effects), rng}

      :prismatic_shard in event.modifiers and packs > 0 ->
        next = if packs > 1, do: [Definition.rule(:normal_packs, packs - 1)], else: []
        {%{event | reward_sources: :normal, effects: next ++ event.effects}, items, rng}

      true ->
        {event, RunItems.resolve_effects(items, [RunItemEffect.new(:normal_packs, rule.amount)]),
         rng}
    end
  end

  defp resolve(event, %{op: :colorless_packs}, packs, items, rng) do
    {event,
     RunItems.resolve_effects(
       items,
       List.duplicate(RunItemEffect.new(:colorless_offer, Quantity.literal(:count, 3)), packs)
     ), rng}
  end

  defp resolve(event, %{op: op, amount: amount}, _, items, rng)
       when op in [:gain_curses, :relic_offer, :gain_relic, :boss_offer] do
    kind = if op == :gain_relic, do: :relic_offer, else: op
    effect = RunItemEffect.new(kind, amount, minimum: if(op == :gain_relic, do: 1, else: 0))
    {event, RunItems.resolve_effects(items, [effect]), rng}
  end

  defp resolve(event, %{op: op, amount: amount}, _, items, rng)
       when op in [:optional_transform, :optional_remove, :optional_upgrade] do
    operation =
      %{
        optional_transform: :transform_cards,
        optional_remove: :remove_cards,
        optional_upgrade: :upgrade_cards
      }[op]

    {event, RunItems.resolve_effects(items, [RunItemEffect.new(operation, amount)]), rng}
  end

  defp resolve(event, %{op: :random_upgrade}, count, items, rng) do
    {copies, rng} = RNG.shuffle(rng, Enum.filter(items.deck, &card(items, &1).upgrade))
    {event, RunItems.upgrade_random(items, Enum.take(copies, count)), rng}
  end

  defp resolve(event, %{op: :remove_cards}, _, items, rng)
       when elem(event.payment, 0) == :card do
    {:card, copy} = event.payment
    {%{event | payment: nil}, RunItems.remove_card(items, copy), rng}
  end

  defp resolve(event, %{op: op}, _, items, rng) when op in [:remove_revealed, :remove_curses] do
    copies =
      case op do
        :remove_revealed -> [Enum.at(event.revealed_cards, event.option.revealed_card_slot)]
        :remove_curses -> Enum.filter(items.deck, &(card(items, &1).kind == :curse))
      end

    items =
      Enum.reduce(
        Enum.filter(copies, &RunItems.removable?(items, &1)),
        items,
        &RunItems.remove_card(&2, &1)
      )

    {event, items, rng}
  end

  defp resolve(event, %{op: op, amount: amount} = rule, count, items, rng)
       when op in [:remove_cards, :remove_tag, :upgrade_cards, :upgrade_first, :transform_cards] do
    filters =
      if(rule.card_tag, do: [CardFilter.tag(rule.card_tag)], else: []) ++
        if rule.rarities != [],
          do: [CardFilter.any(Enum.map(rule.rarities, &CardFilter.rarity/1))],
          else: []

    filter = if filters != [], do: CardFilter.all(filters)

    if op == :remove_tag do
      candidates =
        Enum.filter(
          items.deck,
          &(RunItems.removable?(items, &1) and CardFilter.evaluate(filter, card(items, &1)))
        )

      copy = Enum.find(candidates, &card(items, &1).upgrade) || List.first(candidates)

      {event, if(copy, do: RunItems.remove_card(items, copy), else: items), rng}
    else
      {event,
       RunItems.resolve_effects(items, [
         RunItemEffect.new(op, amount, filter: filter, minimum: count)
       ]), rng}
    end
  end

  defp resolve(event, %{op: :pay_potion}, _, items, rng) do
    {:potion, index} = event.payment
    {state, _} = PotionInventory.discard(items.state, items.owner, index)
    {event, %{items | state: state}, rng}
  end

  defp resolve(event, %{op: op}, _, items, rng)
       when op in [:pay_relic, :take_hidden_relic, :take_revealed_relic, :trade_relic] do
    key =
      case op do
        :take_hidden_relic -> event.hidden_relic
        :take_revealed_relic -> event.revealed_relic
        _ -> elem(event.payment, 1)
      end

    if key do
      %{relic: relic} = Map.fetch!(items.relics, key)
      items = RunItems.pay_relic(items, key)

      items =
        if op == :trade_relic,
          do: RunItems.resolve_effects(items, [Effect.gain_gold(items.owner, relic.price)]),
          else: items

      {event, items, rng}
    else
      {event, items, rng}
    end
  end

  defp card(items, copy), do: Catalog.card!(items.catalog, items.state, copy)
  defp rarity(%{kind: :curse}), do: :curse
  defp rarity(card), do: card.rarity
end
