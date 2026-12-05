defmodule SpireTactical.Features do
  @moduledoc "Pure tactical mechanics preparation and shared array packing for BEAM and browser inference."
  alias Spire.Action

  @version 3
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
    die_step: 6,
    poison_delta: 8
  }
  @ordered_path_width 16
  @token_numbers 5 + @ordered_path_width
  @entity_width length(@roles) + length(@zones) + length(@resources) + 4
  def version, do: @version
  def scales, do: @scales
  def category_key({kind, atom}), do: Atom.to_string(kind) <> "/" <> Atom.to_string(atom)
  def category_key(atom), do: "atom/" <> Atom.to_string(atom)

  @cache_limit 256
  @delta_resources [
    :hp,
    :max_hp,
    :block,
    :energy,
    :gold,
    :strength,
    :weak,
    :vulnerable,
    :miracles
  ]
  @target_summary [
    effective_damage: :damage,
    hit_count: :count,
    block_consumed: :block,
    damage_hp_lost: :hp,
    direct_hp_lost: :hp,
    hp_healed: :hp,
    block_gained: :block,
    block_discarded_from_grants: :block,
    weak_consumed: :weak,
    vulnerable_consumed: :vulnerable
  ]

  def index_input?(name),
    do: name in ~w(tokens token_owners entity_owners actor_entity_idx action_owners)

  def input_shapes do
    %{
      "tokens" => {nil, 3},
      "token_numbers" => {nil, @token_numbers},
      "token_owners" => {nil, 1},
      "entity_owners" => {nil, nil},
      "entity_fields" => {nil, nil, @entity_width},
      "entity_mask" => {nil, nil},
      "actor_entity_idx" => {nil, nil},
      "actor_mask" => {nil, nil},
      "action_owners" => {nil, nil},
      "action_scalars" => {nil, nil, 24},
      "action_joins" => {nil, nil, nil, 3},
      "actor_deltas" => {nil, nil, nil, 22},
      "actor_affected" => {nil, nil, nil},
      "legal_mask" => {nil, nil}
    }
  end

  def prepare(observation, {:play, %Action{}} = reference),
    do: prepare_tactical_frame(observation, [reference], [%{}])

  def prepare_tactical(observation, reference, preview),
    do: prepare_tactical_frame(observation, [reference], [preview])

  def prepare_tactical_frame(observation, references, previews) do
    validate_actions!(observation, references, previews)
    %{state: state, player: player} = observation

    actor_roles =
      Map.new(state.actors, fn {id, actor} ->
        {id, if(id == player, do: :self, else: actor.role)}
      end)

    alive_before = Map.new(state.actors, fn {id, actor} -> {id, actor.hp > 0} end)
    enemy_ids = observation.enemy_order.items
    positions = enemy_ids |> Enum.with_index() |> Map.new()
    actor_ids = [player | enemy_ids] ++ Enum.sort(Map.keys(state.actors) -- [player | enemy_ids])
    zone_view = Map.fetch!(state.zones, player)

    cards =
      for zone <- @zones,
          {ref, details, position} <- entries(Map.fetch!(zone_view, zone)) do
        details =
          if zone == :discard and ref == zone_view[:discard_top],
            do: %{discard_top: true},
            else: details

        mechanics = %{card: Map.fetch!(observation.cards, ref), zone_details: details}
        {{:card, ref}, entity(:card, zone, position, 1, %{}, mechanics, actor_roles)}
      end

    {supply, cards} = Enum.split_with(cards, fn {_, spec} -> elem(spec, 1) == :supply end)

    powers =
      for {id, bag} <- state.powers, {power, count} <- bag.multiplicities do
        role = if power.source_kind == :relic, do: :relic, else: :power
        mechanics = %{owner_role: actor_roles[id], installed: power}

        {{:power, positions[id], actor_roles[id], canonical(power)},
         entity(role, nil, positions[id], count, %{}, mechanics, actor_roles)}
      end

    orbs =
      if state.actors[player].orb_slots > 0 do
        for {orb, effects} <- state.orb_rules.effects do
          mechanics = %{orb: orb, orb_supply: state.orb_rules.supply[orb], orb_effects: effects}
          {{:orb, orb}, entity(:context, nil, nil, 1, %{}, mechanics, actor_roles)}
        end
      else
        []
      end

    actors =
      Enum.map(actor_ids, fn id ->
        actor = state.actors[id]

        mechanics = %{
          actor: Map.drop(actor, @resources),
          intent: observation.enemy_intents[id],
          pattern: observation.enemy_rules[id],
          track: observation.enemy_tracks[id],
          resource_caps: state.resource_caps.actors[id],
          stance: state.stances[id],
          shivs: state.shivs[id],
          poison: state.poison[id]
        }

        {{:actor, id}, entity(actor.role, nil, positions[id], 1, actor, mechanics, actor_roles)}
      end)

    potions =
      [
        {:potion, get_in(state.potions, [player, :items, :items])},
        {:potion_offer, get_in(state.potion_offers, [player, :items])}
      ]
      |> Enum.flat_map(fn {kind, items} -> ordered_entities(items || [], kind, :context) end)

    context = %{
      phase: observation.phase,
      turn: observation.turn,
      die: state.die,
      rules: observation.combat_rules,
      draw_count: zone_view.draw_count,
      player_block_cap: state.resource_caps.actors[player][:block],
      player_row: state.enemy_layout.player_rows[player],
      draw_blocked: zone_view.draw_blocked
    }

    {entities, slots} =
      board(
        entity(:context, nil, nil, 1, %{}, context, actor_roles),
        actors ++ cards ++ collapse_entities(supply) ++ powers ++ orbs ++ potions
      )

    actions =
      Enum.zip_with(references, previews, fn reference, preview ->
        tactical_action(
          observation,
          reference,
          preview,
          actor_roles,
          actor_ids,
          enemy_ids,
          alive_before,
          slots
        )
      end)

    %{
      entities: entities,
      actors: Enum.map(actor_ids, &Map.fetch!(slots, {:actor, &1})),
      actions: actions
    }
  end

  def validate_actions!(observation, references, previews) do
    unless length(references) == length(previews),
      do: raise(ArgumentError, "each candidate requires a preview")

    legal = MapSet.new(observation.legal_actions.items)

    unless Enum.all?(references, &MapSet.member?(legal, &1)),
      do: raise(ArgumentError, "action must be a legal reference in this frame")
  end

  def collapse_entities(entries) do
    entries
    |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))
    |> Enum.map(fn {spec, keys} -> {Enum.sort(keys), put_elem(spec, 3, length(keys))} end)
  end

  def board(context, entries) do
    entries =
      Enum.sort_by(entries, fn {key, spec} ->
        {elem(spec, 0), elem(spec, 1), elem(spec, 2), key}
      end)

    {entities, slots} =
      Enum.with_index(entries, 1)
      |> Enum.map_reduce(%{}, fn {{keys, spec}, index}, slots ->
        slots = Enum.reduce(List.wrap(keys), slots, &Map.put(&2, &1, index))
        {materialize(spec), slots}
      end)

    {[materialize(context) | entities], slots}
  end

  defp canonical(%MapSet{} = items), do: {:set, Enum.sort(Enum.map(items, &canonical/1))}

  defp canonical(value) when is_map(value) do
    {:map,
     value |> Enum.map(fn {key, child} -> {canonical(key), canonical(child)} end) |> Enum.sort()}
  end

  defp canonical(value) when is_list(value), do: Enum.map(value, &canonical/1)

  defp canonical(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> Enum.map(&canonical/1) |> List.to_tuple()

  defp canonical(value), do: value

  def run_entity(role, mechanics, index \\ nil),
    do: entity(role, nil, index, 1, %{}, mechanics, %{})

  def ordered_entities(items, key, role) do
    Enum.with_index(items, fn item, index ->
      {{key, index}, run_entity(role, %{key => item}, index)}
    end)
  end

  defp tactical_action(
         observation,
         reference,
         preview,
         roles,
         actor_ids,
         enemies,
         alive_before,
         slots
       ) do
    {copies, target, energy} = tactical_selection(reference)
    selected = Enum.map(copies, &{:card, &1})
    kind = action_kind(reference)

    affected_enemies = Enum.filter(enemies, &is_map_key(preview[:targets] || %{}, &1))
    targets = if target && length(affected_enemies) <= 1, do: [target], else: affected_enemies

    routes =
      if kind in [:choose_cards, :choose_scry_discards] do
        candidates = get_in(observation.state, [:pending_choice, :candidates, :items]) || []
        candidates |> Enum.reject(&(&1 in copies)) |> Enum.map(&{:card, &1})
      else
        []
      end

    channels = [
      selected ++ List.wrap(tactical_potion(reference)),
      Enum.map(targets, &{:actor, &1}),
      routes
    ]

    enemy_turn = preview[:enemy_turn] || %{}
    incoming = enemy_turn[:incoming_hp_loss]
    after_loss = enemy_turn[:after_hp_loss]
    prevented = enemy_turn[:prevented_hp_loss]
    end_turn = preview[:end_turn] || %{}
    number = action_number(reference)

    scalars = [
      flag(kind == :play),
      flag(is_number(energy)),
      scale(:energy, energy || 0),
      flag(kind == :end_turn),
      flag(is_number(incoming)),
      scale(:hp, incoming || 0),
      flag(is_number(after_loss)),
      scale(:hp, after_loss || 0),
      flag(is_number(prevented)),
      scale(:hp, prevented || 0),
      flag(preview[:outcome] == :won),
      flag(preview[:outcome] == :lost),
      flag(end_turn[:survives_enemy_turn] == true),
      scale(:hp, end_turn[:net_hp_loss_if_end_turn] || 0),
      scale(:count, preview[:known_cards_drawn_count] || 0),
      scale(:count, get_in(preview, [:boundary, :unknown_draws_remaining]) || 0)
    ]

    cleared =
      Enum.flat_map(actor_ids, fn id ->
        case get_in(preview, [:targets, id, :tokens_cleared]) do
          counts when is_map(counts) and map_size(counts) > 0 ->
            [
              %{
                actor_role: roles[id],
                position: Enum.find_index(enemies, &(&1 == id)),
                counts: counts
              }
            ]

          _ ->
            []
        end
      end)

    mechanics = %{
      action_kind: kind,
      action_source: action_source(observation, reference),
      action_detail:
        Map.put(
          Map.take(preview, [
            :phase,
            :poison_pool_remaining_delta,
            :shiv_delta,
            :shivs_gained,
            :shiv_overflow_count,
            :card_play_budget_delta,
            :card_play_budget_spent
          ]),
          :action_number,
          number
        ),
      boundary: preview[:boundary],
      stance: preview[:stance],
      queued_reactions: preview[:queued_reactions],
      tokens_cleared: if(cleared != [], do: cleared)
    }

    action(preview, mechanics, roles, number, channels, scalars, actor_ids, alive_before, slots)
  end

  def action(preview, mechanics, roles, number, channels, extra, actor_ids, alive_before, slots) do
    incidence =
      Enum.map(channels, fn keys ->
        joined =
          Enum.flat_map(keys, fn key ->
            case Map.fetch(slots, key) do
              {:ok, slot} -> [slot]
              :error -> []
            end
          end)

        count = length(joined)
        {count, Map.new(Enum.frequencies(joined), fn {slot, n} -> {slot, n / count} end)}
      end)

    [{sources, _}, {targets, _}, {routes, _}] = incidence
    status = preview[:status]

    scalars =
      [
        flag(status == :resolved),
        flag(status in [:requires_choice, :requires_run_choice]),
        flag(status == :requires_chance),
        flag(status == :requires_reaction),
        sources / 8,
        targets / 8,
        routes / 32,
        flag(is_number(number))
      ] ++ extra

    {deltas, affected} =
      actor_ids |> Enum.map(&actor_delta(preview, &1, alive_before[&1])) |> Enum.unzip()

    %{
      tokens: walk(mechanics, :action, [], 0, roles),
      scalars: scalars,
      joins: Enum.map(incidence, &elem(&1, 1)),
      deltas: deltas,
      affected: affected
    }
  end

  defp actor_delta(preview, id, alive_before) do
    change = get_in(preview, [:actors, id]) || %{}
    target = get_in(preview, [:targets, id])
    delta = change[:delta] || %{}
    alive = Map.get(change, :alive, alive_before)
    poison = change[:poison_delta] || 0
    defeated = (alive_before and not alive) or (target || %{})[:defeated] == true

    values =
      Enum.map(@delta_resources, &scale(&1, Map.get(delta, &1, 0))) ++
        [scale(:poison_delta, poison), flag(alive), flag(defeated)] ++
        Enum.map(@target_summary, fn {field, unit} ->
          scale(unit, Map.get(target || %{}, field, 0))
        end)

    affected =
      target != nil or poison != 0 or alive != alive_before or
        Enum.any?(delta, fn {_, amount} -> amount != 0 end)

    {values, flag(affected)}
  end

  defp tactical_selection({:play, action}), do: {[action.copy], action.target, action.x_energy}
  defp tactical_selection({:discard, copy}), do: {[copy], nil, nil}

  defp tactical_selection({kind, copies}) when kind in [:choose_cards, :choose_scry_discards],
    do: {copies, nil, nil}

  defp tactical_selection({kind, target})
       when kind in [:use_shiv, :choose_shiv_overflow, :choose_enemy, :choose_player],
       do: {[], target, nil}

  defp tactical_selection(_), do: {[], nil, nil}

  defp tactical_potion({kind, slot}) when kind in [:use_potion, :discard_potion],
    do: {:potion, slot}

  defp tactical_potion({kind, slot}) when kind in [:claim_potion_offer, :skip_potion_offer],
    do: {:potion_offer, slot}

  defp tactical_potion(_), do: nil

  def action_kind(action) when is_atom(action), do: action
  def action_kind(action), do: elem(action, 0)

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

  def pack(prepared, %{version: @version, vocabulary: vocabulary}) do
    entities = capacity(prepared, :entities) |> bucket(4) |> max(4)
    actions = capacity(prepared, :actions) |> action_capacity()
    actors = capacity(prepared, :actors) |> actor_capacity()

    {rows, {_, groups}} =
      Enum.map_reduce(prepared, {1, %{[] => 0}}, fn frame, groups ->
        frame = frame || %{entities: [], actors: [], actions: []}
        {entity_owners, groups} = Enum.map_reduce(frame.entities, groups, &assign_group/2)
        {action_owners, groups} = Enum.map_reduce(frame.actions, groups, &assign_group/2)

        empty_action = %{scalars: zeros(24), joins: [%{}, %{}, %{}], deltas: [], affected: []}
        candidates = pad(frame.actions, actions, empty_action)

        row = %{
          "entity_fields" =>
            pad(Enum.map(frame.entities, & &1.fields), entities, zeros(@entity_width)),
          "entity_mask" => live_mask(frame.entities, entities),
          "entity_owners" => pad(entity_owners, entities, 0),
          "actor_entity_idx" => pad(frame.actors, actors, 0),
          "actor_mask" => live_mask(frame.actors, actors),
          "action_owners" => pad(action_owners, actions, 0),
          "action_scalars" => Enum.map(candidates, & &1.scalars),
          "action_joins" =>
            Enum.map(candidates, fn action ->
              Enum.map(0..(entities - 1), fn slot ->
                Enum.map(action.joins, &Map.get(&1, slot, 0.0))
              end)
            end),
          "actor_deltas" => Enum.map(candidates, &pad(&1.deltas, actors, zeros(22))),
          "actor_affected" => Enum.map(candidates, &pad(&1.affected, actors, 0.0)),
          "legal_mask" => live_mask(frame.actions, actions)
        }

        {row, groups}
      end)

    packed =
      for {tokens, group} <- Enum.sort_by(groups, &elem(&1, 1)),
          {field, tag, parent, numbers} <- tokens do
        categories = Enum.map([field, tag, parent], &Map.get(vocabulary, &1, 1))
        {categories, numbers, [group]}
      end

    {categories, numbers, owners} = unzip_tokens(packed)
    token_capacity = max(512, bucket(length(packed), 512))

    rows
    |> hd()
    |> Map.new(fn {name, _} -> {name, Enum.map(rows, &Map.fetch!(&1, name))} end)
    |> Map.merge(%{
      "tokens" => pad(categories, token_capacity, [0, 0, 0]),
      "token_numbers" => pad(numbers, token_capacity, zeros(@token_numbers)),
      "token_owners" => pad(owners, token_capacity, [0])
    })
  end

  defp capacity(frames, key), do: Enum.max(Enum.map(frames, &length((&1 && &1[key]) || [])))
  defp live_mask(items, capacity), do: pad(List.duplicate(1.0, length(items)), capacity, 0.0)

  defp action_capacity(count) when count <= 2, do: 2
  defp action_capacity(count) when count <= 4, do: 4
  defp action_capacity(count), do: bucket(count, 8)

  defp actor_capacity(count) when count <= 1, do: 1
  defp actor_capacity(count) when count <= 4, do: 4
  defp actor_capacity(count) when count <= 8, do: 8

  defp assign_group(%{tokens: tokens}, {next, indices}) do
    case indices do
      %{^tokens => owner} -> {owner, {next, indices}}
      _ -> {next, {next + 1, Map.put(indices, tokens, next)}}
    end
  end

  defp unzip_tokens(packed) do
    {categories, numbers, owners} =
      Enum.reduce(packed, {[], [], []}, fn {category, number, owner}, {cs, ns, os} ->
        {[category | cs], [number | ns], [owner | os]}
      end)

    {Enum.reverse(categories), Enum.reverse(numbers), Enum.reverse(owners)}
  end

  defp entries(%{ordering: :ordered, items: items}),
    do: Enum.with_index(items, fn ref, index -> {ref, nil, index} end)

  defp entries(%{ordering: :unordered, items: %MapSet{} = items}),
    do: Enum.map(items, &{&1, nil, nil})

  defp entries(%{ordering: :unordered, items: items}),
    do: Enum.map(items, fn {ref, details} -> {ref, details, nil} end)

  def entity(role, zone, position, count, actor, mechanics, actor_roles),
    do: {role, zone, position, count, Map.take(actor, @resources), mechanics, actor_roles}

  defp materialize({role, zone, position, count, actor, mechanics, roles}) do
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

    %{fields: fields, tokens: entity_tokens(role, mechanics, roles)}
  end

  defp entity_tokens(role, mechanics, roles) do
    head = token(:entity, {:node, :record}, [], 0)

    children =
      mechanics
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.flat_map(fn {field, child} ->
        if static_field?(role, field, mechanics) and child != nil do
          static_tokens(child, field, roles)
        else
          walk(child, field, [:entity], 1, roles)
        end
      end)

    [head | children]
  end

  defp static_field?(_role, :card, %{zone_details: nil}), do: true
  defp static_field?(:relic, field, _) when field in [:relic, :installed], do: true

  defp static_field?(_role, field, _),
    do:
      field in [
        :owned_card,
        :orb_effects,
        :pattern,
        :track,
        :map_room,
        :map_path,
        :upcoming_boss,
        :boss_member
      ]

  # Each inference or data preparation process holds at most this many entries.
  # Clear at capacity so cached definitions cannot accumulate across campaigns.
  defp static_tokens(value, field, roles) do
    key = if field == :installed, do: {field, value, roles}, else: {field, value}
    cache = Process.get({__MODULE__, :static_tokens}, %{})

    case Map.fetch(cache, key) do
      {:ok, tokens} ->
        tokens

      :error ->
        tokens = walk(value, field, [:entity], 1, if(field == :installed, do: roles, else: %{}))
        cache = if map_size(cache) >= @cache_limit, do: %{}, else: cache
        Process.put({__MODULE__, :static_tokens}, Map.put(cache, key, tokens))
        tokens
    end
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

  def scale(unit, amount), do: amount / Map.get(@scales, unit, @scales.count)
  def flag(true), do: 1.0
  def flag(false), do: 0.0
  def zeros(size), do: List.duplicate(0.0, size)
  defp bucket(count, size), do: div(count + size - 1, size) * size
  defp pad(values, size, item), do: values ++ List.duplicate(item, size - length(values))
end
