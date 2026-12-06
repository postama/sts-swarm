defmodule SpireTactical.RunFeatures do
  @moduledoc "Shared public run decision features for native and browser inference."
  import SpireTactical.Features,
    only: [
      action: 9,
      action_kind: 1,
      board: 2,
      collapse_entities: 1,
      entity: 7,
      flag: 1,
      ordered_entities: 3,
      run_entity: 2,
      run_entity: 3,
      scale: 2,
      validate_actions!: 3,
      zeros: 1
    ]

  @doc "Encodes matching legal run references and public consequence previews in candidate order."
  def prepare_run_frame(observation, references, previews) do
    validate_actions!(observation, references, previews)

    {player, actor} =
      Enum.find(observation.items.state.actors, fn {_, a} -> a.role == :player end)

    context =
      observation
      |> Map.take([
        :region,
        :floor,
        :ascension,
        :bosses_defeated,
        :phase,
        :room,
        :act_keys,
        :act_four_unlocked
      ])
      |> Map.put(:run_character, observation.character)

    {entities, slots} =
      board(run_entity(:context, context), run_entities(observation, player, actor))

    routes = Enum.group_by(observation.map.paths.items, &elem(&1, 0), &elem(&1, 1))
    alive = %{player => actor.hp > 0}

    actions =
      Enum.zip_with(references, previews, fn reference, preview ->
        {kind, source, targets, detail} = run_selection(reference)
        reachable = reachable_rooms(routes, Enum.filter(targets, &match?({:room, _}, &1)))

        route_keys =
          Enum.flat_map(reachable, fn id ->
            [{:room, id} | Enum.map(Map.get(routes, id, []), &{:path, id, &1})]
          end)

        number =
          if is_number(detail), do: detail, else: (is_map(detail) && detail[:die_step]) || nil

        mechanics = %{
          action_kind: kind,
          action_detail: detail,
          boundary: preview[:boundary]
        }

        keys = get_in(preview, [:keys_gained, :items]) || []

        scalars =
          [
            scale(:count, preview[:carried_deck_size_delta] || 0),
            scale(:count, preview[:relic_count_delta] || 0),
            Enum.count(keys) / 4,
            scale(:energy, number || 0),
            flag(kind == :enter_room),
            flag(match?({:shop, _}, reference)),
            flag(
              observation.room == :campfire and kind in [:rest, :smith, :recall, :finish_room]
            ),
            flag(
              kind in [
                :reveal_reward,
                :claim_reward,
                :skip_reward,
                :claim_run_reward,
                :skip_run_reward,
                :claim_gold,
                :claim_sapphire,
                :claim_bonus_potion,
                :skip_bonus_potion,
                :discard_for_reward,
                :reveal_encounter_reward,
                :skip_encounter_reward
              ] or
                match?({:claim_reward, _, _}, reference)
            )
          ] ++ zeros(8)

        action(
          preview,
          mechanics,
          %{},
          number,
          [[source], targets, route_keys],
          scalars,
          [player],
          alive,
          slots
        )
      end)

    %{entities: entities, actors: [Map.fetch!(slots, :player)], actions: actions}
  end

  defp run_entities(o, player, actor) do
    state = o.items.state
    inventory = state.potions[player]

    bottled =
      case o.items.bottled do
        %{items: copies} -> copies
        %{multiplicities: associations} -> Enum.map(Map.keys(associations), & &1.copy)
      end

    deck =
      for {copy, card} <- o.items.deck.items do
        mechanics = %{owned_card: run_card(card), bottled: copy in bottled}
        {{:card, copy}, run_entity(:card, mechanics)}
      end

    player_entity =
      entity(
        :player,
        nil,
        nil,
        1,
        actor,
        %{
          gold: actor.gold,
          potion_capacity: if(inventory, do: inventory.limit),
          potion_count: if(inventory, do: length(inventory.items.items), else: 0),
          potion_deck_count: state.potion_deck_count,
          die: state.die
        },
        %{}
      )

    rooms =
      o.map.rooms.items
      |> Enum.group_by(& &1.row)
      |> Map.new(fn {row, nodes} ->
        nodes = Enum.sort_by(nodes, & &1.key)
        {row, Enum.with_index(nodes)}
      end)
      |> Map.values()
      |> Enum.concat()
      |> Map.new(fn {room, column} ->
        {room.key,
         Map.merge(Map.delete(room, :key), %{
           map_column: column,
           current_room: room.key == o.position,
           start_room: room.key == o.map.start
         })}
      end)

    map_rooms =
      for {key, room} <- rooms, do: {{:room, key}, run_entity(:context, %{map_room: room})}

    paths =
      for {from, to} <- o.map.paths.items do
        {{:path, from, to},
         run_entity(:context, %{map_path: %{from: rooms[from], to: rooms[to]}})}
      end

    boss =
      case o.boss do
        %{members: %{items: members}} = boss ->
          [
            {:boss, run_entity(:context, %{upcoming_boss: Map.delete(boss, :members)})}
            | ordered_entities(members, :boss_member, :enemy)
          ]

        nil ->
          []
      end

    offers =
      Enum.flat_map(o.rewards.unrevealed.items, fn kind ->
        offer_entities({:reward, kind}, %{
          reward_kind: kind,
          gold: if(kind == :gold, do: o.rewards.gold)
        })
      end) ++
        Enum.flat_map(o.rewards.revealed, fn {kind, offer} ->
          offer_entities({:reward, kind}, Map.put(offer, :reward_kind, kind))
        end)

    shop =
      if o.shop do
        stock =
          Enum.map(o.shop.stock.items, &Map.update!(&1, :item, fn item -> run_card(item) end))

        ordered_entities(stock, :shop_stock, :context)
      else
        []
      end

    encounter_offers =
      Enum.map(o.items.encounter_rewards.unrevealed.items, fn kind ->
        {{:encounter_reward, kind}, run_entity(:context, %{encounter_reward: kind})}
      end)

    campfire =
      if o.room == :campfire do
        o.legal_actions.items
        |> Enum.map(&action_kind/1)
        |> Enum.filter(&(&1 in [:rest, :smith, :recall, :finish_room]))
        |> Enum.uniq()
        |> Enum.map(&{{:campfire, &1}, run_entity(:context, %{campfire_action: &1})})
      else
        []
      end

    context = %{
      shop: if(o.shop, do: Map.delete(o.shop, :stock)),
      encounter_gold: o.items.encounter_rewards.gold
    }

    [
      {:player, player_entity},
      {:services, run_entity(:context, context)}
      | collapse_entities(deck) ++
          map_rooms ++
          paths ++
          boss ++
          offers ++
          encounter_offers ++
          shop ++
          campfire ++
          ordered_entities(o.items.relics.items, :relic, :relic) ++
          ordered_entities(if(inventory, do: inventory.items.items, else: []), :potion, :context) ++
          ordered_entities(o.rewards.bonus_potions.items, :bonus_potion, :context) ++
          ordered_entities(
            get_in(state, [:potion_offers, player, :items]) || [],
            :potion_offer,
            :context
          ) ++
          offer_entities(:pending, o.items.pending) ++
          event_entities(:event, o.event) ++
          event_entities(:neow, o.opening) ++
          Enum.map(state.die_controls.items, fn {slot, rule} ->
            {{:die_control, slot}, run_entity(:context, %{die_control: rule})}
          end)
    ]
  end

  @doc false
  def run_card(%{upgrade: _} = card) do
    card
    |> Map.put(:upgrade_mechanics, card.upgrade)
    |> Map.put(:removal_mechanics, card.on_master_deck_remove)
    |> Map.put(:card_rarity, card.rarity)
  end

  def run_card(item), do: item

  defp offer_entities(_key, nil), do: []

  defp offer_entities(key, offer) do
    cards = get_in(offer, [:cards, :items]) || []
    detail = Map.drop(offer, [:cards, :candidates, :targets])

    items =
      Enum.with_index(cards, fn item, index ->
        mechanics = %{
          offered_item: run_card(item),
          reward_kind: offer[:reward_kind] || offer[:kind]
        }

        {{key, index}, run_entity(:context, mechanics, index)}
      end)

    [{key, run_entity(:context, %{offer: detail})} | items]
  end

  defp event_entities(_kind, nil), do: []

  defp event_entities(kind, event) do
    [
      {{kind, :state}, run_entity(:context, %{kind => Map.delete(event, :options)})}
      | Enum.map(event.options.items, fn {index, option} ->
          {{kind, index}, run_entity(:context, %{kind => option})}
        end)
    ]
  end

  defp reachable_rooms(routes, targets) do
    Enum.reduce(targets, MapSet.new(), fn {:room, id}, seen -> reachable(routes, id, seen) end)
  end

  defp reachable(routes, id, seen) do
    if id in seen do
      seen
    else
      Enum.reduce(Map.get(routes, id, []), MapSet.put(seen, id), &reachable(routes, &1, &2))
    end
  end

  defp run_selection({:enter_room, id}), do: {:enter_room, {:room, id}, [{:room, id}], nil}

  defp run_selection({:ignore_path, relic, id}),
    do: {:ignore_path, {:relic, relic}, [{:room, id}], nil}

  defp run_selection({:smith, copy}), do: {:smith, {:campfire, :smith}, [{:card, copy}], nil}
  defp run_selection({:activate_relic, i}), do: {:activate_relic, {:relic, i}, [], nil}
  defp run_selection({kind, i}) when kind in [:neow, :event], do: {kind, {kind, i}, [], nil}
  defp run_selection({:event, i, payment}), do: {:event, {:event, i}, [payment], elem(payment, 0)}

  defp run_selection({:shop, {kind, i}}) when kind in [:buy_shop_item, :return_shop_item],
    do: {kind, {:shop_stock, i}, [], nil}

  defp run_selection({:shop, {:shop_remove, copy}}),
    do: {:shop_remove, :services, [{:card, copy}], nil}

  defp run_selection({:shop, {:discard_shop_potion, i}}),
    do: {:discard_shop_potion, {:potion, i}, [], nil}

  defp run_selection({:shop, kind}), do: {kind, :services, [], nil}

  defp run_selection({kind, reward}) when kind in [:reveal_reward, :claim_reward, :skip_reward],
    do: {kind, {:reward, reward}, [], reward}

  defp run_selection({:claim_reward, reward, action}),
    do: offer_selection(action, {:reward, reward})

  defp run_selection({kind, i}) when kind in [:claim_bonus_potion, :skip_bonus_potion],
    do: {kind, {:bonus_potion, i}, [], nil}

  defp run_selection({:discard_for_reward, i}), do: {:discard_for_reward, {:potion, i}, [], nil}

  defp run_selection({:item, {kind, reward}})
       when kind in [:reveal_encounter_reward, :skip_encounter_reward],
       do: {kind, {:encounter_reward, reward}, [], reward}

  defp run_selection({kind, action}) when kind in [:item, :combat_item],
    do: offer_selection(action, :pending)

  defp run_selection(:claim_sapphire), do: {:claim_sapphire, {:reward, :relic}, [], nil}
  defp run_selection(kind) when is_atom(kind), do: {kind, {:campfire, kind}, [], nil}

  defp offer_selection({:choose_run_cards, copies}, offer),
    do:
      {:choose_run_cards, offer, Enum.map(copies, &{:card, &1}),
       %{selected_count: length(copies)}}

  defp offer_selection({:claim_run_reward, i}, offer),
    do: {:claim_run_reward, {offer, i}, [], nil}

  defp offer_selection({:jump_room, id}, offer), do: {:jump_room, offer, [{:room, id}], nil}
  defp offer_selection({:select_item_deck, deck}, offer), do: {:select_item_deck, offer, [], deck}

  defp offer_selection({:die_control, i, value}, offer),
    do: {:die_control, {:die_control, i}, [offer], %{die_step: value}}

  defp offer_selection({kind, i}, _offer) when kind in [:use_potion, :discard_potion],
    do: {kind, {:potion, i}, [], nil}

  defp offer_selection({kind, i}, _offer) when kind in [:claim_potion_offer, :skip_potion_offer],
    do: {kind, {:potion_offer, i}, [], nil}

  defp offer_selection({kind, reward}, offer),
    do: {kind, offer, [], if(is_atom(reward), do: reward)}

  defp offer_selection(kind, offer) when is_atom(kind), do: {kind, offer, [], nil}
end
