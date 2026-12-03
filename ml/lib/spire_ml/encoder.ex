defmodule SpireML.Encoder do
  @moduledoc "Tensorizes public combat and run action candidates. References are used only while joining the frame."
  alias Spire.Action

  @version 2
  @roles [:context, :player, :enemy, :card, :relic, :power]
  @zones [
    :hand,
    :known_top,
    :known_draw,
    :discard,
    :exhaust,
    :supply,
    :playing,
    :scry,
    :attached,
    :powers
  ]
  @resources [:hp, :max_hp, :block, :energy, :strength, :weak, :vulnerable, :miracles]
  @scales %{
    hp: 20,
    max_hp: 20,
    damage: 8,
    block: 20,
    energy: 6,
    strength: 8,
    weak: 4,
    vulnerable: 4,
    miracles: 5,
    count: 8,
    turns: 8,
    gold: 70,
    die_step: 6
  }
  @ordered_path_width 16
  @token_numbers 5 + @ordered_path_width
  @entity_width length(@roles) + length(@zones) + length(@resources) + 4
  @label_scales [20.0, 20.0, 20.0, 20.0, 1.0]

  def schema(examples) do
    examples
    |> Stream.map(&prepare(&1.observation, &1.action))
    |> schema_from_prepared()
  end

  def schema_from_prepared(prepared) do
    vocabulary = prepared |> token_categories() |> Enum.with_index(2) |> Map.new()
    %{version: @version, vocabulary: vocabulary, scales: @scales, label_scales: @label_scales}
  end

  def replay_schema(prepared, nil) do
    schema = schema_from_prepared(prepared)
    Map.put(schema, :vocabulary_capacity, max(2048, 2 * (map_size(schema.vocabulary) + 2)))
  end

  def replay_schema(prepared, %{vocabulary_capacity: capacity} = schema) do
    first = map_size(schema.vocabulary) + 2

    new_entries =
      prepared
      |> token_categories()
      |> Enum.reject(&Map.has_key?(schema.vocabulary, &1))
      |> Enum.take(capacity - first)
      |> Enum.with_index(first)

    %{schema | vocabulary: Enum.into(new_entries, schema.vocabulary)}
  end

  # Standalone checkpoints allocate one embedding row per vocabulary index.
  def replay_schema(_prepared, %{vocabulary: _} = schema), do: schema

  defp token_categories(prepared) do
    prepared
    |> Stream.flat_map(& &1.entities)
    |> Stream.flat_map(& &1.tokens)
    |> Stream.flat_map(fn {field, tag, parent, _numbers} -> [field, tag, parent] end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def input_shapes do
    %{
      "entity_fields" => {nil, nil, @entity_width},
      "entity_mask" => {nil, nil},
      "tokens" => {nil, 3},
      "token_numbers" => {nil, @token_numbers},
      "token_owners" => {nil, 1},
      "entity_owners" => {nil, nil},
      "action" => {nil, 3},
      "joins" => {nil, nil, 2}
    }
  end

  def prepare(observation, {:play, %Action{} = action} = reference) do
    target = action.target || List.first(observation.enemy_order.items)

    {prepared, _shared} =
      prepare_pair(observation, reference, [action.copy], target, action.x_energy, nil, nil)

    prepared
  end

  def prepare_tactical(observation, reference, preview) do
    {copies, target, energy} = tactical_selection(reference)

    {prepared, _shared} =
      prepare_pair(observation, reference, copies, target, energy, preview, nil)

    prepared
  end

  def prepare_tactical_frame(observation, references, previews) do
    {prepared, _} =
      references
      |> Enum.zip(previews)
      |> Enum.map_reduce(%{}, fn {reference, preview}, cache ->
        {copies, target, energy} = tactical_selection(reference)

        {prepared, shared} =
          prepare_pair(observation, reference, copies, target, energy, preview, cache[target])

        {prepared, Map.put(cache, target, shared)}
      end)

    prepared
  end

  @doc "Encodes matching legal run references and public consequence previews in candidate order."
  def prepare_run_frame(observation, references, previews) do
    unless length(references) == length(previews),
      do: raise(ArgumentError, "each candidate requires a preview")

    {player, actor} =
      Enum.find(observation.items.state.actors, fn {_, a} -> a.role == :player end)

    shared = run_entities(observation, player, actor)
    routes = Enum.group_by(observation.map.paths.items, &elem(&1, 0), &elem(&1, 1))

    Enum.zip_with(references, previews, fn reference, preview ->
      unless reference in observation.legal_actions.items,
        do: raise(ArgumentError, "action must be a legal reference in this frame")

      {kind, source, targets, detail} = run_selection(reference)
      reachable = reachable_rooms(routes, Enum.filter(targets, &match?({:room, _}, &1)))

      entities =
        Enum.map(shared, fn {key, entity} ->
          secondary = key in targets or route_member?(key, reachable)
          %{entity | joins: [flag(key == source), flag(secondary)]}
        end)

      {deck, other} = Enum.split_with(entities, &match?(%{deck_copy: true}, &1))
      deck = Enum.map(deck, &Map.delete(&1, :deck_copy))

      deck = collapse_entities(deck)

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
        |> Map.merge(%{
          run_character: observation.character,
          action_kind: kind,
          action_detail: detail,
          consequence:
            Map.put(Map.delete(preview, :actors), :player_change, preview.actors[player])
        })

      %{entities: Enum.sort([run_entity(:context, context) | deck ++ other]), action: zeros(3)}
    end)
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
        {{:card, copy}, Map.put(run_entity(:card, mechanics), :deck_copy, true)}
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
      | deck ++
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

  defp run_card(%{upgrade: _} = card) do
    card
    |> Map.put(:upgrade_mechanics, card.upgrade)
    |> Map.put(:removal_mechanics, card.on_master_deck_remove)
    |> Map.put(:card_rarity, card.rarity)
  end

  defp run_card(item), do: item

  defp collapse_entities(entities) do
    Enum.map(Enum.frequencies(entities), fn {entity, count} ->
      %{entity | fields: List.replace_at(entity.fields, -3, scale(:count, count))}
    end)
  end

  defp run_entity(role, mechanics, index \\ nil),
    do: entity(role, nil, index, 1, %{}, mechanics, %{})

  defp ordered_entities(items, key, role) do
    Enum.with_index(items, fn item, index ->
      {{key, index}, run_entity(role, %{key => item}, index)}
    end)
  end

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

  defp route_member?({:room, id}, reachable), do: id in reachable
  defp route_member?({:path, from, _}, reachable), do: from in reachable
  defp route_member?(_, _), do: false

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

  defp tactical_selection({:play, action}), do: {[action.copy], action.target, action.x_energy}
  defp tactical_selection({:discard, copy}), do: {[copy], nil, nil}

  defp tactical_selection({kind, copies}) when kind in [:choose_cards, :choose_scry_discards],
    do: {copies, nil, nil}

  defp tactical_selection({kind, target})
       when kind in [:use_shiv, :choose_shiv_overflow, :choose_enemy, :choose_player],
       do: {[], target, nil}

  defp tactical_selection(_), do: {[], nil, nil}

  defp actor_roles(actors, player, target) do
    Map.new(actors, fn
      {^player, _} -> {player, :self}
      {^target, _} -> {target, :selected_enemy}
      {id, actor} -> {id, actor.role}
    end)
  end

  defp shared_entities(observation, target) do
    %{state: state, player: player} = observation
    actor_roles = actor_roles(state.actors, player, target)
    zone_view = Map.fetch!(state.zones, player)

    cards =
      for zone <- @zones,
          {ref, details, position} <- entries(Map.fetch!(zone_view, zone)) do
        details =
          if zone == :discard and ref == zone_view[:discard_top],
            do: %{discard_top: true},
            else: details

        mechanics = %{card: Map.fetch!(observation.cards, ref), zone_details: details}
        {ref, zone, entity(:card, zone, position, 1, %{}, mechanics, actor_roles)}
      end

    powers =
      for {id, bag} <- state.powers,
          {power, count} <- bag.multiplicities do
        role = if power.source_kind == :relic, do: :relic, else: :power
        mechanics = %{owner_role: actor_roles[id], installed: power}
        entity(role, nil, nil, count, %{}, mechanics, actor_roles)
      end

    # Held Orbs are already encoded on their actor as an unordered bag.
    # Keep each type's public supply and effects together in the same entity.
    orb_rules =
      if state.actors[player].orb_slots > 0 do
        for {orb, effects} <- state.orb_rules.effects do
          mechanics = %{orb: orb, orb_supply: state.orb_rules.supply[orb], orb_effects: effects}
          entity(:context, nil, nil, 1, %{}, mechanics, actor_roles)
        end
      else
        []
      end

    {actor_roles, zone_view, cards, powers ++ orb_rules}
  end

  defp prepare_pair(observation, reference, copies, target, energy, preview, shared) do
    unless reference in observation.legal_actions.items,
      do: raise(ArgumentError, "action must be a legal reference in this frame")

    %{state: state, player: player} = observation

    {actor_roles, zone_view, cards, state_entities} =
      shared = shared || shared_entities(observation, target)

    actor_entities =
      state.actors
      |> Enum.map(fn {id, actor} ->
        index = Enum.find_index(observation.enemy_order.items, &(&1 == id))

        mechanics = %{
          actor:
            Map.drop(actor, [
              :hp,
              :max_hp,
              :block,
              :energy,
              :strength,
              :weak,
              :vulnerable,
              :miracles
            ]),
          intent: observation.enemy_intents[id],
          pattern: observation.enemy_rules[id],
          track: observation.enemy_tracks[id],
          resource_caps: state.resource_caps.actors[id],
          stance: state.stances[id],
          shivs: state.shivs[id],
          poison: state.poison[id]
        }

        mechanics =
          if preview do
            Map.put(mechanics, :consequence, %{
              change: preview.actors[id],
              target: preview.targets[id]
            })
          else
            mechanics
          end

        actor.role
        |> entity(nil, index, 1, actor, mechanics, actor_roles)
        |> Map.put(:joins, [0.0, flag(id == target)])
      end)

    {supply, cards} = Enum.split_with(cards, fn {_, zone, _} -> zone == :supply end)

    select_card = fn {ref, _, card} ->
      if ref in copies, do: %{card | joins: [1.0, 0.0]}, else: card
    end

    card_entities =
      Enum.map(cards, select_card) ++ collapse_entities(Enum.map(supply, select_card))

    potion_entities =
      [
        {:potion, get_in(state.potions, [player, :items, :items])},
        {:potion_offer, get_in(state.potion_offers, [player, :items])}
      ]
      |> Enum.flat_map(fn {kind, items} -> ordered_entities(items || [], kind, :context) end)
      |> Enum.map(fn {key, entity} ->
        %{entity | joins: [flag(key == tactical_potion(reference)), 0.0]}
      end)

    context = %{
      phase: observation.phase,
      turn: observation.turn,
      die: state.die,
      rules: observation.combat_rules,
      draw_count: zone_view.draw_count,
      player_block_cap: state.resource_caps.actors[player][:block]
    }

    context =
      if preview do
        mechanics = Map.drop(preview, [:actors, :targets])

        Map.merge(context, %{
          consequence: mechanics,
          action_kind: action_kind(reference),
          action_source: action_source(observation, reference),
          action_number: action_number(reference),
          player_row: state.enemy_layout.player_rows[player],
          draw_blocked: zone_view.draw_blocked
        })
      else
        context
      end

    context = entity(:context, nil, nil, 1, %{}, context, actor_roles)

    entities =
      Enum.sort([context | actor_entities ++ card_entities ++ state_entities ++ potion_entities])

    {%{
       entities: entities,
       action: [
         flag(action_kind(reference) == :play),
         flag(not is_nil(energy)),
         scale(:energy, energy || 0)
       ]
     }, shared}
  end

  defp tactical_potion({kind, slot}) when kind in [:use_potion, :discard_potion],
    do: {:potion, slot}

  defp tactical_potion({kind, slot}) when kind in [:claim_potion_offer, :skip_potion_offer],
    do: {:potion_offer, slot}

  defp tactical_potion(_), do: nil

  defp action_kind(action) when is_atom(action), do: action
  defp action_kind(action), do: elem(action, 0)

  defp action_source(observation, {:reaction, slot}) do
    observation.state.reactions.pending.items
    |> Enum.flat_map(&Enum.to_list(&1.items))
    |> Enum.find(&(&1.slot == slot))
    |> then(&if(&1, do: Map.delete(&1, :slot)))
  end

  defp action_source(observation, {:die_control, slot, _}),
    do: observation.state.die_controls.items[slot]

  defp action_source(observation, {kind, _} = action) when kind in [:use_relic, :activate_power],
    do: observation.activation_sources[action]

  defp action_source(observation, {:choose_option, choice}) do
    observation.state.pending_choice.spec.options
    |> case do
      options when is_list(options) and is_integer(choice) -> Enum.at(options, choice)
      %{items: options} -> Enum.find(options, &(Map.get(&1, :key) == choice))
      options when is_map(options) -> Map.get(options, choice)
      _ -> nil
    end
  end

  defp action_source(_observation, _action), do: nil

  defp action_number({:die_control, _, value}), do: value
  defp action_number({_kind, number}) when is_number(number), do: number
  defp action_number(_action), do: nil

  def batch(prepared, %{version: @version, vocabulary: vocabulary}) do
    entity_count = prepared |> Enum.map(&length(&1.entities)) |> Enum.max() |> bucket(4)

    rows =
      Enum.map(prepared, fn frame ->
        real = length(frame.entities)

        entities =
          pad(frame.entities, entity_count, %{fields: zeros(@entity_width), joins: zeros(2)})

        %{
          "entity_fields" => Enum.map(entities, & &1.fields),
          "entity_mask" => pad(List.duplicate(1.0, real), entity_count, 0.0),
          "action" => frame.action,
          "joins" => Enum.map(entities, & &1.joins)
        }
      end)

    {entity_owners, {_, groups}} =
      Enum.map_reduce(prepared, {1, %{[] => 0}}, fn frame, groups ->
        {owners, groups} =
          Enum.map_reduce(frame.entities, groups, fn %{tokens: tokens}, {next, indices} ->
            case indices do
              %{^tokens => owner} -> {owner, {next, indices}}
              _ -> {next, {next + 1, Map.put(indices, tokens, next)}}
            end
          end)

        {pad(owners, entity_count, 0), groups}
      end)

    packed =
      for {tokens, group} <- Enum.sort_by(groups, &elem(&1, 1)),
          {field, tag, parent, numbers} <- tokens do
        categories = Enum.map([field, tag, parent], &Map.get(vocabulary, &1, 1))
        {categories, numbers, [group]}
      end

    {categories, numbers, owners} = unzip_tokens(packed)
    token_capacity = max(512, bucket(length(packed), 512))
    sink = [0]

    rows
    |> hd()
    |> Map.new(fn {name, _} ->
      {name, Nx.tensor(Enum.map(rows, &Map.fetch!(&1, name)), type: :f32)}
    end)
    |> Map.merge(%{
      "tokens" => Nx.tensor(pad(categories, token_capacity, [0, 0, 0]), type: :s32),
      "token_numbers" =>
        Nx.tensor(pad(numbers, token_capacity, zeros(@token_numbers)), type: :f32),
      "token_owners" => Nx.tensor(pad(owners, token_capacity, sink), type: :s32),
      "entity_owners" => Nx.tensor(entity_owners, type: :s32)
    })
  end

  defp unzip_tokens(packed) do
    {categories, numbers, owners} =
      Enum.reduce(packed, {[], [], []}, fn {category, number, owner}, {cs, ns, os} ->
        {[category | cs], [number | ns], [owner | os]}
      end)

    {Enum.reverse(categories), Enum.reverse(numbers), Enum.reverse(owners)}
  end

  def normalized_labels(labels), do: Enum.zip_with(labels, @label_scales, &(&1 / &2))
  def label_scales, do: @label_scales

  defp entries(%{ordering: :ordered, items: items}),
    do: Enum.with_index(items, fn ref, index -> {ref, nil, index} end)

  defp entries(%{ordering: :unordered, items: %MapSet{} = items}),
    do: Enum.map(items, &{&1, nil, nil})

  defp entries(%{ordering: :unordered, items: items}),
    do: Enum.map(items, fn {ref, details} -> {ref, details, nil} end)

  defp entity(role, zone, position, count, actor, mechanics, actor_roles) do
    fields =
      Enum.map(@roles, &flag(&1 == role)) ++
        Enum.map(@zones, &flag(&1 == zone)) ++
        Enum.map(@resources, &scale(&1, Map.get(actor, &1, 0))) ++
        [
          if(actor[:max_hp], do: actor.hp / actor.max_hp, else: 0.0),
          scale(:count, count),
          flag(not is_nil(position)),
          scale(:count, position || 0)
        ]

    %{fields: fields, tokens: walk(mechanics, :entity, [], 0, actor_roles), joins: [0.0, 0.0]}
  end

  defp walk(nil, _field, _path, _depth, _roles), do: []

  defp walk(value, field, path, depth, _roles) when is_atom(value),
    do: [token(field, {:enum, value}, path, depth)]

  defp walk(value, field, path, depth, roles) when is_binary(value) do
    case Map.fetch(roles, value) do
      {:ok, role} -> [token(field, {:actor_ref, role}, path, depth)]
      :error -> []
    end
  end

  defp walk(value, field, [:entity, :consequence, :enemy_turn] = path, depth, _roles)
       when is_number(value) and
              field in [:incoming_hp_loss, :after_hp_loss, :prevented_hp_loss],
       do: [token(field, {:quantity, :hp}, path, depth, scale(:hp, value))]

  defp walk(value, field, path, depth, _roles) when is_number(value),
    do: [token(field, :number, path, depth, scale(field, value))]

  defp walk(%{op: :literal, unit: unit, value: value}, field, path, depth, _roles) do
    [token(field, {:quantity, unit}, path, depth, scale(unit, value))]
  end

  defp walk(%{favorable: numerator, total: denominator}, field, path, depth, _roles) do
    [token(field, :probability, path, depth, numerator / denominator)]
  end

  defp walk(%{ordering: :ordered, items: items}, field, path, depth, roles),
    do: ordered(items, field, path, depth, roles)

  defp walk(%{ordering: :unordered, multiplicities: counts}, field, path, depth, roles) do
    entries =
      Enum.map(counts, fn {value, count} ->
        value
        |> walk(:member, path, depth + 1, roles)
        |> Enum.map(fn {field, tag, parent, numbers} ->
          {field, tag, parent, List.update_at(numbers, 4, &(&1 * scale(:count, count)))}
        end)
      end)

    [token(field, :bag, path, depth) | Enum.concat(Enum.sort(entries))]
  end

  defp walk(%{ordering: :unordered, items: %MapSet{} = items}, field, path, depth, roles) do
    members = items |> Enum.map(&walk(&1, :member, path, depth + 1, roles)) |> Enum.sort()
    [token(field, :set, path, depth) | Enum.concat(members)]
  end

  defp walk(value, field, path, depth, roles) when is_list(value),
    do: ordered(value, field, path, depth, roles)

  defp walk(value, field, path, depth, roles) when is_tuple(value),
    do: ordered(Tuple.to_list(value), field, path, depth, roles)

  defp walk(value, field, path, depth, roles) when is_map(value) and not is_struct(value) do
    # Definition metadata and upgrade branches are outside this combat task.
    fields =
      Map.drop(value, [:op, :rarity, :character, :upgrade, :printed_cost, :on_master_deck_remove])

    head = token(field, {:node, Map.get(value, :op, :record)}, path, depth)

    children =
      fields
      |> Enum.sort()
      |> Enum.flat_map(fn {key, child} ->
        if is_atom(key), do: walk(child, key, path ++ [field], depth + 1, roles), else: []
      end)

    [head | children]
  end

  defp walk(%_{} = value, _field, _path, _depth, _roles),
    do:
      raise(ArgumentError, "unexpected struct in public mechanics: #{inspect(value.__struct__)}")

  defp ordered(items, field, path, depth, roles) do
    children =
      Enum.with_index(items, fn value, index ->
        walk(value, :item, path ++ [index + 1], depth + 1, roles)
      end)

    [token(field, :sequence, path, depth, scale(:count, length(items))) | Enum.concat(children)]
  end

  defp token(field, tag, path, depth, amount \\ 0.0) do
    {positions, ancestors} = Enum.split_with(path, &is_integer/1)

    numbers = [
      amount,
      depth / 16,
      length(positions) / @ordered_path_width,
      flag(amount != 0),
      1.0
    ]

    positions = Enum.map(positions, &scale(:count, &1))

    scope =
      Enum.find(
        Enum.reverse(ancestors),
        List.last(ancestors),
        &(&1 in [:then, :else, :condition, :yes, :no])
      )

    {{:field, field}, tag, {:scope, scope}, numbers ++ pad(positions, @ordered_path_width, 0.0)}
  end

  defp scale(unit, amount), do: amount / Map.get(@scales, unit, @scales.count)
  defp flag(true), do: 1.0
  defp flag(false), do: 0.0
  defp zeros(size), do: List.duplicate(0.0, size)
  defp bucket(count, size), do: div(count + size - 1, size) * size
  defp pad(values, size, item), do: values ++ List.duplicate(item, size - length(values))
end
