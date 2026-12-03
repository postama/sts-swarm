defmodule Spire.Codec do
  @moduledoc "Versioned, canonical JSON for worker state and compositional rule exchange."
  alias Spire.{
    Actor,
    CardEconomy,
    HpLossGuard,
    Orbs,
    OrbModifier,
    Autoplay,
    VirtualAttack,
    Shivs,
    Poison,
    FinishCard,
    FinishScry,
    Action,
    Card,
    CardCost,
    CardPlayRule,
    CardMove,
    CardRef,
    CardRetention,
    CardCostGrant,
    CardFilter,
    ChooseCards,
    ChooseEnemy,
    ChoosePlayer,
    ChooseOption,
    Choices,
    Catalog,
    Combat,
    CombatStats,
    Condition,
    Die,
    Deferred,
    DrawControl,
    DrawAndPlay,
    DieControl,
    DieAbilityCopy,
    Effect,
    HitBonus,
    Event,
    EnemyMove,
    EnemyLayout,
    EnemySelection,
    EnemyPattern,
    EnemyTrack,
    Program,
    Power,
    PowerRestriction,
    PowerChange,
    Potion,
    PotionInventory,
    PotionReward,
    RunItemEffect,
    RunItemHandoff,
    RunItemHook,
    RunItems,
    Run,
    RunMap,
    RunRewards,
    RunEvent,
    RunEventDefinition,
    Merchant,
    Relic,
    PendingChoice,
    Quantity,
    ReactionState,
    Reactions,
    State,
    Scry,
    Stance,
    StanceChange,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  # Worker/replay version 1 is frozen. Incompatible changes need a new version
  # and an explicit compatibility policy (docs/worker-checkpoints.md).
  @schema_version 1
  def schema_version, do: @schema_version

  @effects [
    :defeat_if_hp_at_most,
    :gain_miracles,
    :spend_miracles,
    :apply_poison,
    :roll_die,
    :reroll_enemy_die,
    :gain_strength,
    :lose_strength,
    :apply_weak,
    :remove_weak,
    :apply_vulnerable,
    :remove_vulnerable,
    :damage,
    :gain_block,
    :lose_block,
    :lose_hp,
    :heal,
    :gain_energy,
    :gain_gold,
    :lose_gold,
    :lose_energy,
    :spend_energy,
    :draw
  ]
  @units [
    :damage,
    :hp,
    :block,
    :energy,
    :gold,
    :count,
    :strength,
    :weak,
    :vulnerable,
    :poison,
    :die_face
  ]
  @resources [
    :gold,
    :card_block_bonus,
    :miracles,
    :poison,
    :shivs,
    :strength,
    :weak,
    :vulnerable,
    :hp,
    :max_hp,
    :hp_lost_this_turn,
    :block,
    :energy,
    :hand_count,
    :power_count,
    :orb_count,
    :lightning_count,
    :frost_count,
    :dark_count,
    :orb_type_count,
    :draw_count,
    :discard_count,
    :exhaust_count
  ]
  @comparisons [:eq, :lt, :lte, :gt, :gte]
  @zone_fields [
    :supply,
    :draw,
    :hand,
    :discard,
    :exhaust,
    :playing,
    :powers,
    :scry,
    :attached,
    :draw_blocked,
    :retained,
    :retain_grants,
    :free_grants,
    :cost_discounts,
    :known_top,
    :known_draw
  ]

  def encode_rule(rule), do: encode("rule", worker_data(rule))

  def decode_rule(json), do: json |> envelope!("rule") |> rule!()

  def encode_trigger(%Trigger{} = trigger), do: encode("trigger", worker_data(trigger))
  def decode_trigger(json), do: json |> envelope!("trigger") |> trigger!()

  def encode_enemy_pattern(%EnemyPattern{} = pattern),
    do: encode("enemy_pattern", worker_data(pattern))

  def decode_enemy_pattern(json), do: json |> envelope!("enemy_pattern") |> enemy_pattern!()

  def encode_die_control(%DieControl{} = control),
    do: encode("die_control", DieControl.mechanics(control))

  def decode_die_control(json), do: json |> envelope!("die_control") |> die_control!()

  def encode_potion(%Potion{} = potion), do: encode("potion", worker_data(potion))
  def decode_potion(json), do: json |> envelope!("potion") |> potion!()

  def encode_relic(%Relic{} = relic), do: encode("relic", relic_data(relic))
  def decode_relic(json), do: json |> envelope!("relic") |> relic!()

  @doc "Trusted run item snapshot, including hidden reward decks and resumable decisions."
  def encode_run_items(%RunItems{} = run) do
    data = %{
      state: :json.decode(encode_state(run.state)),
      catalog: :json.decode(encode_catalog(run.catalog)),
      owner: run.owner,
      deck: run.deck,
      bottled: run.bottled,
      relics:
        Map.new(run.relics, fn {key, entry} ->
          {key,
           %{
             relic: relic_data(entry.relic),
             charges: entry.charges,
             source: Map.get(entry, :source)
           }}
        end),
      order: run.order,
      decks:
        Map.new(run.decks, fn {kind, cards} -> {kind, Enum.map(cards, &run_reward_data/1)} end),
      pending: run_offer_data(run.pending),
      queue: Enum.map(run.queue, &run_queue_data/1),
      room_targets: run.room_targets,
      room_jump: run.room_jump,
      active_encounter: run.active_encounter,
      encounter_sequence: run.encounter_sequence,
      encounter_gold: run.encounter_gold,
      encounter_items: run.encounter_items,
      combat_item: if(run.combat_item, do: worker_data(run.combat_item))
    }

    encode("run_items", data)
  end

  def decode_run_items(json) do
    node =
      envelope!(json, "run_items")
      |> Map.put_new("active_encounter", :null)
      |> Map.put_new("encounter_sequence", 0)
      |> Map.put_new("encounter_gold", 0)
      |> Map.put_new("encounter_items", [])
      |> drop_retired_fields!([{"reward_modifiers", []}, {"reward_character", :null}])

    keys!(node, [
      "state",
      "catalog",
      "owner",
      "deck",
      "bottled",
      "relics",
      "order",
      "decks",
      "pending",
      "queue",
      "room_targets",
      "room_jump",
      "active_encounter",
      "encounter_sequence",
      "encounter_gold",
      "encounter_items",
      "combat_item"
    ])

    state = decode_state(IO.iodata_to_binary(canonical(node["state"])))
    catalog = decode_catalog(IO.iodata_to_binary(canonical(node["catalog"])))

    decks =
      Map.new(node["decks"], fn {kind, cards} ->
        kind =
          enum!(
            kind,
            [:normal, :rare, :relic, :curse, :colorless, :boss] ++ RunItems.foreign_deck_kinds()
          )

        {kind, Enum.map(cards, &run_reward!(&1, kind))}
      end)

    relics =
      Map.new(node["relics"], fn {key, entry} ->
        entry = Map.put_new(entry, "source", :null)
        keys!(entry, ["relic", "charges", "source"])
        relic = relic!(entry["relic"])
        unless relic.key == key, do: raise(ArgumentError, "invalid owned relic key")
        charges = if entry["charges"] != :null, do: nonnegative!(entry["charges"])
        owned = %{relic: relic, charges: charges}

        owned =
          if entry["source"] == :null,
            do: owned,
            else: Map.put(owned, :source, enum!(entry["source"], [:relic, :boss]))

        {key, owned}
      end)

    unless Enum.sort(node["order"]) == Enum.sort(Map.keys(relics)),
      do: raise(ArgumentError, "invalid acquired relic order")

    RunItems.new(state, node["owner"], catalog, node["deck"],
      bottled: node["bottled"],
      relics: relics,
      order: node["order"],
      decks: decks,
      pending: run_offer!(node["pending"]),
      queue: Enum.map(node["queue"], &run_queue_rule!/1),
      room_targets: node["room_targets"],
      room_jump: nullable(node["room_jump"]),
      active_encounter: nullable(node["active_encounter"]),
      encounter_sequence: nonnegative!(node["encounter_sequence"]),
      encounter_gold: nonnegative!(node["encounter_gold"]),
      encounter_items:
        Enum.map(node["encounter_items"], &enum!(&1, Spire.EncounterReward.item_kinds())),
      combat_item: if(node["combat_item"] != :null, do: rule!(node["combat_item"]))
    )
  end

  @run_regions [:exordium, :city, :beyond, :ending]
  @run_characters [:ironclad, :silent, :defect, :watcher]
  @run_kinds [:combat, :elite, :event, :campfire, :treasure, :shop, :boss]
  @run_rewards [
    :gold,
    :normal,
    :upgraded_normal,
    :rare,
    :boss,
    :relic,
    :potion,
    :upgrade
  ]
  @run_phases [
    :entry,
    :encounter,
    :room,
    :travel,
    :boss_defeated,
    :combat,
    :lost,
    :won,
    :event_entry,
    :event,
    :event_combat,
    :opening_start,
    :opening_choice
  ]
  @run_event_ops [
    :boss_offer,
    :colorless_packs,
    :damage,
    :equip,
    :gain_colorless,
    :gain_curses,
    :gain_gold,
    :gain_max_hp,
    :gain_normal,
    :gain_potions,
    :gain_rare,
    :gain_relic,
    :heal,
    :heal_full,
    :lose_all_gold,
    :lose_gold,
    :lose_hp,
    :lose_max_hp,
    :normal_offer,
    :normal_packs,
    :pay_potion,
    :pay_relic,
    :random_upgrade,
    :rare_offer,
    :relic_offer,
    :remove_cards,
    :remove_curses,
    :remove_revealed,
    :remove_tag,
    :roll,
    :take_hidden_relic,
    :take_revealed_relic,
    :trade_relic,
    :transform_cards,
    :upgrade_cards,
    :upgrade_first
  ]
  @run_simple_actions [
    :advance_region,
    :begin_combat,
    :claim_sapphire,
    :end_run,
    :finish_combat,
    :finish_room,
    :open_combat_item,
    :recall,
    :rest,
    :resume_combat_item
  ]
  @shop_simple_actions [:close_shop, :return_shop_stock]
  @shop_index_actions [:buy_shop_item, :discard_shop_potion, :return_shop_item]
  @run_index_actions [:discard_for_reward, :claim_bonus_potion, :skip_bonus_potion]
  @run_string_actions [:activate_relic, :enter_room, :neow, :smith]

  @doc "Trusted worker checkpoint for a full run, including private decks and RNG."
  def encode_run(%Run{} = run) do
    run
    |> Map.from_struct()
    |> Map.merge(%{
      items: :json.decode(encode_run_items(run.items)),
      maps: Map.new(run.maps, fn {region, map} -> {region, run_map_data(map)} end),
      combat: if(run.combat, do: :json.decode(encode_combat(run.combat))),
      rng: run.rng.state,
      active_encounter: if(run.active_encounter, do: Tuple.to_list(run.active_encounter)),
      rewards: run_rewards_data(run.rewards),
      shop: run_shop_data(run.shop),
      event: run_event_data(run.event),
      opening: run_event_data(run.opening),
      event_encounter: run_event_option_data(run.event_encounter)
    })
    |> then(&encode("run", &1))
  end

  def decode_run(json) do
    node =
      envelope!(json, "run")
      |> drop_retired_fields!([
        {"daily", []},
        {"daily_event", false},
        {"daily_transform", false},
        {"daily_outcomes", %{"specialized_card" => :null, "sealed_rarities" => :null}},
        {"quick_start", :null},
        {"draft", :null},
        {"specialized", []}
      ])
      |> Map.delete("neow_complete")

    values = run_fields!(node, Run)

    maps =
      Map.new(values.maps, fn {region, map} -> {enum!(region, @run_regions), run_map!(map)} end)

    region = enum!(values.region, @run_regions)
    phase = enum!(values.phase, @run_phases)
    rng = nonnegative!(values.rng)
    ascension = nonnegative!(values.ascension)
    map = Map.fetch!(maps, region)

    unless rng < 2 ** 64 and ascension <= 13 and
             (is_nil(values.position) or Map.has_key?(map.rooms, values.position)) and
             Enum.all?(values.maps_revealed, &Map.has_key?(map.rooms, &1)) and
             phase == :combat == not is_nil(values.combat) do
      raise ArgumentError, "invalid run checkpoint"
    end

    character = run_optional_enum!(values.character, @run_characters)
    items = values.items |> nested_json() |> decode_run_items()

    struct!(
      Run,
      Map.merge(values, %{
        items: items,
        maps: maps,
        region: region,
        phase: phase,
        floor: nonnegative!(values.floor),
        bosses_defeated: nonnegative!(values.bosses_defeated),
        uncertain_future: run_boolean!(values.uncertain_future),
        act_four_unlocked: run_boolean!(values.act_four_unlocked),
        colorless_unlocked: run_boolean!(values.colorless_unlocked),
        enemy_pools: run_enemy_pools!(values.enemy_pools),
        rng: Spire.RNG.new(rng),
        character: character,
        act_keys: Enum.map(values.act_keys, &enum!(&1, [:ruby, :sapphire, :emerald])),
        event_decks:
          Map.new(values.event_decks, fn {region, keys} ->
            {enum!(region, @run_regions), run_strings!(keys)}
          end),
        encounter_decks: run_encounter_decks!(values.encounter_decks),
        active_encounter: run_active_encounter!(values.active_encounter),
        combat: if(values.combat, do: decode_combat(nested_json(values.combat))),
        rewards: run_rewards!(values.rewards),
        shop: run_shop!(values.shop),
        event: run_event!(values.event),
        opening: run_event!(values.opening),
        event_encounter: run_event_option!(values.event_encounter)
      })
    )
  end

  def encode_run_action(action), do: encode("run_action", run_action_data(action))
  def decode_run_action(json), do: json |> envelope!("run_action") |> run_action!()

  defp run_action_data({op, action}) when op in [:item, :combat_item, :combat] do
    encoded =
      if op == :combat, do: encode_combat_action(action), else: encode_run_item_action(action)

    %{op: op, action: :json.decode(encoded)}
  end

  defp run_action_data({:claim_reward, kind, action}) do
    action = if action == :take, do: nil, else: :json.decode(encode_run_item_action(action))
    %{op: :claim_reward, kind: kind, action: action}
  end

  defp run_action_data({:event, key, {kind, value}}),
    do: %{op: :event, value: key, payment: [kind, value]}

  defp run_action_data({:ignore_path, key, room}),
    do: %{op: :ignore_path, value: [key, room]}

  defp run_action_data({:shop, action}) when is_atom(action), do: %{op: :shop, action: [action]}
  defp run_action_data({:shop, {action, value}}), do: %{op: :shop, action: [action, value]}

  defp run_action_data({op, value})
       when op in @run_index_actions or op in @run_string_actions or
              op in [:reveal_reward, :skip_reward, :claim_reward],
       do: %{op: op, value: value}

  defp run_action_data(op) when op in @run_simple_actions, do: %{op: op}

  defp run_action!(%{"op" => op} = node) do
    case op do
      op when op in ["item", "combat", "combat_item"] ->
        keys!(node, ["op", "action"])
        kind = enum!(op, [:item, :combat, :combat_item])
        json = nested_json(node["action"])

        {kind,
         if(kind == :combat, do: decode_combat_action(json), else: decode_run_item_action(json))}

      "shop" ->
        keys!(node, ["op", "action"])
        {:shop, run_shop_action!(node["action"])}

      "claim_reward" when is_map_key(node, "kind") ->
        keys!(node, ["op", "kind", "action"])

        value =
          if node["action"] == :null,
            do: :take,
            else: decode_run_item_action(nested_json(node["action"]))

        {:claim_reward, enum!(node["kind"], @run_rewards), value}

      "event" when is_map_key(node, "payment") ->
        keys!(node, ["op", "value", "payment"])
        {:event, run_string!(node["value"]), run_payment!(node["payment"])}

      op when is_map_key(node, "value") ->
        keys!(node, ["op", "value"])
        run_parameter_action!(op, node["value"])

      op ->
        keys!(node, ["op"])
        enum!(op, @run_simple_actions)
    end
  end

  defp run_parameter_action!("event", key), do: {:event, run_string!(key)}

  defp run_parameter_action!("ignore_path", [key, room]),
    do: {:ignore_path, run_string!(key), run_string!(room)}

  defp run_parameter_action!(op, value)
       when op in ["reveal_reward", "skip_reward", "claim_reward"],
       do: {enum!(op, [:reveal_reward, :skip_reward, :claim_reward]), enum!(value, @run_rewards)}

  defp run_parameter_action!(op, value)
       when op in ["discard_for_reward", "claim_bonus_potion", "skip_bonus_potion"],
       do: {enum!(op, @run_index_actions), nonnegative!(value)}

  defp run_parameter_action!(op, value), do: {enum!(op, @run_string_actions), run_string!(value)}

  defp run_shop_action!([op]), do: enum!(op, @shop_simple_actions)
  defp run_shop_action!(["shop_remove", copy]), do: {:shop_remove, run_string!(copy)}
  defp run_shop_action!([op, index]), do: {enum!(op, @shop_index_actions), nonnegative!(index)}

  defp drop_retired_fields!(node, defaults) do
    Enum.reduce(defaults, node, fn {key, default}, current ->
      unless Map.get(current, key, default) == default,
        do: raise(ArgumentError, "checkpoint uses a retired run mode")

      Map.delete(current, key)
    end)
  end

  defp run_fields!(node, module) do
    fields = module |> struct() |> Map.from_struct() |> Map.keys()
    keys!(node, Enum.map(fields, &Atom.to_string/1))
    Map.new(fields, &{&1, nullable(Map.fetch!(node, Atom.to_string(&1)))})
  end

  defp nested_json(node), do: IO.iodata_to_binary(canonical(node))

  defp run_string!(value) when is_binary(value) and value != "", do: value
  defp run_string!(_), do: raise(ArgumentError, "invalid run identifier")
  defp run_strings!(values) when is_list(values), do: Enum.map(values, &run_string!/1)
  defp run_strings!(_values), do: raise(ArgumentError, "invalid run string list")

  defp run_boolean!(value) when is_boolean(value), do: value
  defp run_boolean!(_value), do: raise(ArgumentError, "invalid run boolean")

  defp run_enemy_pools!(pools) when is_map(pools),
    do: Map.new(pools, fn {key, members} -> {run_string!(key), run_strings!(members)} end)

  defp run_enemy_pools!(_pools), do: raise(ArgumentError, "invalid run enemy pools")
  defp run_optional_enum!(nil, _allowed), do: nil
  defp run_optional_enum!(value, allowed), do: enum!(value, allowed)

  defp run_map_data(map) do
    rooms = for key <- Enum.sort(Map.keys(map.rooms)), do: Map.from_struct(map.rooms[key])
    %{rooms: rooms, start: map.start, paths: Enum.map(map.paths, &Tuple.to_list/1)}
  end

  defp run_map!(node) do
    keys!(node, ["rooms", "start", "paths"])

    rooms =
      Enum.map(node["rooms"], fn room ->
        fields = room |> Map.put_new("token_back", :null) |> run_fields!(RunMap.Room)

        struct!(RunMap.Room, %{
          fields
          | kind: enum!(fields.kind, @run_kinds),
            token_back: run_optional_enum!(fields.token_back, [:dark, :light])
        })
      end)

    paths = Enum.map(node["paths"], fn [from, to] -> {run_string!(from), run_string!(to)} end)
    RunMap.new(rooms, paths, run_string!(node["start"]))
  end

  defp run_active_encounter!(nil), do: nil

  defp run_active_encounter!([kind, key]),
    do: {enum!(kind, [:combat, :elite, :boss]), run_string!(key)}

  defp run_encounter_decks!(decks) do
    Map.new(decks, fn {region, deck} ->
      {enum!(region, @run_regions),
       Map.new(deck, fn {kind, keys} ->
         {enum!(kind, [:first, :combat, :elite, :boss]), run_strings!(keys)}
       end)}
    end)
  end

  defp run_rewards_data(rewards) do
    %{
      hidden: rewards.hidden,
      bonus_potions: Enum.map(rewards.bonus_potions, &worker_data/1),
      revealed:
        Map.new(rewards.revealed, fn
          {:potion, potion} -> {:potion, worker_data(potion)}
          {kind, offer} -> {kind, run_offer_data(offer)}
        end)
    }
  end

  defp run_rewards!(node) do
    node = Map.put_new(node, "bonus_potions", [])
    keys!(node, ["hidden", "revealed", "bonus_potions"])

    %RunRewards{
      bonus_potions: Enum.map(node["bonus_potions"], &potion!/1),
      hidden:
        Map.new(node["hidden"], fn {kind, amount} ->
          {enum!(kind, @run_rewards), nonnegative!(amount)}
        end),
      revealed:
        Map.new(node["revealed"], fn
          {"potion", potion} -> {:potion, potion!(potion)}
          {kind, offer} -> {enum!(kind, @run_rewards), run_offer!(offer)}
        end)
    }
  end

  defp run_shop_data(nil), do: nil

  defp run_shop_data(shop) do
    %{
      closing: shop.closing,
      removed: shop.removed,
      stock:
        Enum.map(shop.stock, fn offer ->
          item =
            if is_struct(offer.item, Potion),
              do: worker_data(offer.item),
              else: run_reward_data(offer.item)

          %{offer | item: item}
        end)
    }
  end

  defp run_shop!(nil), do: nil

  defp run_shop!(node) do
    keys!(node, ["closing", "removed", "stock"])

    stock =
      Enum.map(node["stock"], fn offer ->
        keys!(offer, ["source", "item", "price"])
        source = enum!(offer["source"], [:normal, :rare, :colorless, :relic, :potion])

        item =
          if source == :potion,
            do: potion!(offer["item"]),
            else: run_reward!(offer["item"], source)

        %{source: source, item: item, price: nonnegative!(offer["price"])}
      end)

    %Merchant{closing: node["closing"], removed: node["removed"], stock: stock}
  end

  defp run_event_data(nil), do: nil

  defp run_event_data(event) do
    definition =
      event.definition
      |> Map.from_struct()
      |> Map.update!(:options, &Enum.map(&1, fn option -> run_event_option_data(option) end))

    event
    |> Map.from_struct()
    |> Map.merge(%{
      definition: definition,
      option: run_event_option_data(event.option),
      payment: if(event.payment, do: Tuple.to_list(event.payment)),
      effects: Enum.map(event.effects, &run_event_rule_data/1)
    })
  end

  defp run_event!(nil), do: nil

  defp run_event!(node) do
    node = Map.put_new(node, "available_encounters", ["combat", "elite"])

    fields =
      node
      |> Map.delete("pending_curse")
      |> drop_retired_fields!([{"modifiers", []}, {"reward_sources", :null}])
      |> run_fields!(RunEvent)

    definition = run_fields!(fields.definition, RunEventDefinition)

    definition =
      struct!(RunEventDefinition, %{
        definition
        | options: Enum.map(definition.options, &run_event_option!/1),
          select_relic: run_optional_enum!(definition.select_relic, [:hidden, :visible])
      })

    struct!(RunEvent, %{
      fields
      | definition: definition,
        option: run_event_option!(fields.option),
        payment: run_payment!(fields.payment),
        payment_rarity: run_optional_enum!(fields.payment_rarity, CardFilter.rarities()),
        available_encounters:
          Enum.map(fields.available_encounters, &enum!(&1, [:combat, :elite])),
        effects: Enum.map(fields.effects, &run_event_rule!/1)
    })
  end

  defp run_payment!(nil), do: nil
  defp run_payment!(["potion", index]), do: {:potion, nonnegative!(index)}
  defp run_payment!([tag, key]), do: {enum!(tag, [:card, :relic]), run_string!(key)}

  defp run_event_option_data(nil), do: nil

  defp run_event_option_data(option) do
    option
    |> Map.from_struct()
    |> Map.merge(%{
      combat_reward: if(option.combat_reward, do: Map.from_struct(option.combat_reward)),
      effects: Enum.map(option.effects, &run_event_rule_data/1)
    })
  end

  defp run_event_option!(nil), do: nil

  defp run_event_option!(node) do
    fields = run_fields!(Map.put_new(node, "encounter_room", false), RunEventDefinition.Option)

    encounter =
      if is_list(fields.encounter),
        do: run_strings!(fields.encounter),
        else: run_optional_enum!(fields.encounter, [:combat, :elite])

    struct!(RunEventDefinition.Option, %{
      fields
      | encounter: encounter,
        combat_reward: if(fields.combat_reward, do: encounter_reward!(fields.combat_reward)),
        excluded_character: run_optional_enum!(fields.excluded_character, @run_characters),
        effects: Enum.map(fields.effects, &run_event_rule!/1)
    })
  end

  defp run_event_rule_data(rule) do
    rule
    |> Map.from_struct()
    |> Map.update!(:amount, &Quantity.mechanics/1)
    |> Map.update!(:relic, fn
      %Relic{} = relic -> relic_data(relic)
      key -> key
    end)
  end

  defp run_event_rule!(node) do
    fields = run_fields!(node, RunEventDefinition.Rule)

    struct!(RunEventDefinition.Rule, %{
      fields
      | amount: quantity!(fields.amount),
        op: enum!(fields.op, @run_event_ops),
        relic: if(is_map(fields.relic), do: relic!(fields.relic), else: fields.relic),
        card_tag: run_optional_enum!(fields.card_tag, CardFilter.tags()),
        card_rarity: run_optional_enum!(fields.card_rarity, CardFilter.rarities()),
        character: run_optional_enum!(fields.character, @run_characters),
        rarities: Enum.map(fields.rarities, &enum!(&1, CardFilter.rarities()))
    })
  end

  def encode_run_item_action(op)
      when op in [
             :skip_run_reward,
             :claim_gold,
             :skip_encounter_gold,
             :buy_item,
             :skip_item_purchase,
             :lock_event_die
           ],
      do: encode("run_item_action", %{op: op})

  def encode_run_item_action({op, value})
      when op in [
             :jump_room,
             :claim_run_reward,
             :choose_run_cards,
             :select_item_deck,
             :reveal_encounter_reward,
             :skip_encounter_reward
           ],
      do: encode("run_item_action", %{op: op, value: value})

  def encode_run_item_action(action),
    do:
      encode("run_item_action", %{op: :shared, action: :json.decode(encode_combat_action(action))})

  def decode_run_item_action(json) do
    node = envelope!(json, "run_item_action")

    case node["op"] do
      op
      when op in [
             "skip_run_reward",
             "claim_gold",
             "skip_encounter_gold",
             "buy_item",
             "skip_item_purchase",
             "lock_event_die"
           ] ->
        keys!(node, ["op"])

        enum!(op, [
          :skip_run_reward,
          :claim_gold,
          :skip_encounter_gold,
          :buy_item,
          :skip_item_purchase,
          :lock_event_die
        ])

      "jump_room" ->
        keys!(node, ["op", "value"])
        unless is_binary(node["value"]), do: raise(ArgumentError, "invalid destination room")
        {:jump_room, node["value"]}

      "claim_run_reward" ->
        keys!(node, ["op", "value"])
        {:claim_run_reward, nonnegative!(node["value"])}

      "choose_run_cards" ->
        keys!(node, ["op", "value"])
        cards = node["value"]

        unless is_list(cards) and Enum.all?(cards, &is_binary/1) and Enum.uniq(cards) == cards,
          do: raise(ArgumentError, "invalid master-deck selection")

        {:choose_run_cards, cards}

      "select_item_deck" ->
        keys!(node, ["op", "value"])
        {:select_item_deck, enum!(node["value"], [:potion, :relic])}

      op when op in ["reveal_encounter_reward", "skip_encounter_reward"] ->
        keys!(node, ["op", "value"])

        {enum!(op, [:reveal_encounter_reward, :skip_encounter_reward]),
         enum!(node["value"], Spire.EncounterReward.item_kinds())}

      "shared" ->
        keys!(node, ["op", "action"])
        decode_combat_action(IO.iodata_to_binary(canonical(node["action"])))

      _ ->
        raise ArgumentError, "invalid run item action"
    end
  end

  def encode_card(%Card{} = card), do: encode("card", card_data(card))
  def decode_card(json), do: json |> envelope!("card") |> card!()

  def encode_catalog(%Catalog{} = catalog) do
    encode(
      "catalog",
      %{
        definitions: Map.new(catalog.definitions, fn {id, card} -> {id, card_data(card)} end),
        copies: catalog.copies
      }
    )
  end

  def decode_catalog(json) do
    node = envelope!(json, "catalog")
    keys!(node, ["definitions", "copies"])

    cards =
      Enum.map(node["definitions"], fn {id, data} ->
        card = card!(data)
        unless card.key == id, do: raise(ArgumentError, "definition key mismatch")
        card
      end)

    Catalog.new(cards, node["copies"])
  end

  def encode_action(%Action{} = action),
    do:
      encode(
        "action",
        %{op: :play_card, copy: action.copy, target: action.target, x_energy: action.x_energy}
      )

  def decode_action(json) do
    node = envelope!(json, "action")
    keys!(node, ["op", "copy", "target", "x_energy"])
    unless node["op"] == "play_card", do: raise(ArgumentError, "unknown action")
    Action.play_card(node["copy"], nullable(node["target"]), nullable(node["x_energy"]))
  end

  def encode_combat(%Combat{} = combat) do
    encode(
      "combat",
      %{
        state: :json.decode(encode_state(combat.state)),
        catalog: :json.decode(encode_catalog(combat.catalog)),
        player: combat.player,
        encounter_reward:
          if(combat.encounter_reward, do: Map.from_struct(combat.encounter_reward)),
        run_encounter: combat.run_encounter,
        enemy_order: combat.enemy_order,
        enemy_rules:
          Map.new(combat.enemy_rules, fn {id, pattern} ->
            {id, worker_data(pattern)}
          end),
        enemy_tracks:
          Map.new(combat.enemy_tracks, fn {id, track} -> {id, Map.from_struct(track)} end),
        pending_intents: combat.pending_intents,
        phase: combat.phase,
        turn: combat.turn,
        hand_size: combat.hand_size,
        energy_per_turn: combat.energy_per_turn,
        remaining_enemies: combat.remaining_enemies,
        acting_enemy: combat.acting_enemy,
        end_protected: combat.end_protected,
        ethereal_reactions: combat.ethereal_reactions,
        wrath_end_pending: combat.wrath_end_pending
      }
    )
  end

  def decode_combat(json) do
    node =
      envelope!(json, "combat")
      |> Map.put_new("encounter_reward", :null)
      |> Map.put_new("run_encounter", :null)

    keys!(node, [
      "state",
      "catalog",
      "player",
      "encounter_reward",
      "run_encounter",
      "enemy_order",
      "enemy_rules",
      "enemy_tracks",
      "pending_intents",
      "phase",
      "turn",
      "hand_size",
      "energy_per_turn",
      "remaining_enemies",
      "acting_enemy",
      "end_protected",
      "ethereal_reactions",
      "wrath_end_pending"
    ])

    state = node["state"] |> canonical() |> IO.iodata_to_binary() |> decode_state()
    catalog = node["catalog"] |> canonical() |> IO.iodata_to_binary() |> decode_catalog()
    rules = Map.new(node["enemy_rules"], fn {id, pattern} -> {id, enemy_pattern!(pattern)} end)

    tracks =
      Map.new(node["enemy_tracks"], fn {id, track} ->
        {id, enemy_track!(track, Map.fetch!(rules, id))}
      end)

    Combat.new(state, catalog, node["player"], node["enemy_order"], rules,
      phase: enum!(node["phase"], Combat.phases()),
      encounter_reward: encounter_reward!(node["encounter_reward"]),
      run_encounter: nullable(node["run_encounter"]),
      turn: node["turn"],
      hand_size: node["hand_size"],
      energy_per_turn: node["energy_per_turn"],
      remaining_enemies: node["remaining_enemies"],
      acting_enemy: nullable(node["acting_enemy"]),
      enemy_tracks: tracks,
      pending_intents: node["pending_intents"],
      end_protected: node["end_protected"],
      ethereal_reactions: node["ethereal_reactions"],
      wrath_end_pending: node["wrath_end_pending"]
    )
  end

  defp encounter_reward!(:null), do: nil

  defp encounter_reward!(node) do
    keys!(node, ["key", "gold", "potion", "relic", "upgrade"])

    Spire.EncounterReward.validate!(%Spire.EncounterReward{
      key: node["key"],
      gold: node["gold"],
      potion: node["potion"],
      relic: node["relic"],
      upgrade: node["upgrade"]
    })
  end

  def encode_combat_action(:end_turn), do: encode("combat_action", %{op: :end_turn})
  def encode_combat_action(:lock_die), do: encode("combat_action", %{op: :lock_die})

  def encode_combat_action({:face_row, row}) when is_integer(row) and row >= 0,
    do: encode("combat_action", %{op: :face_row, row: row})

  def encode_combat_action({:die_control, id, choice}) when is_binary(id),
    do: encode("combat_action", %{op: :die_control, id: id, choice: choice})

  def encode_combat_action({:reaction, id}) when is_integer(id) and id >= 0,
    do: encode("combat_action", %{op: :reaction, id: id})

  def encode_combat_action({op, index})
      when op in [:discard_potion, :skip_potion_offer, :claim_potion_offer] and
             is_integer(index) and index >= 0,
      do: encode("combat_action", %{op: op, index: index})

  def encode_combat_action({:use_potion, index}) when is_integer(index) and index >= 0,
    do: encode("combat_action", %{op: :use_potion, index: index})

  def encode_combat_action(:use_miracle), do: encode("combat_action", %{op: :use_miracle})

  def encode_combat_action({:discard, copy}) when is_binary(copy),
    do: encode("combat_action", %{op: :discard, copy: copy})

  def encode_combat_action({:choose_cards, cards}) when is_list(cards),
    do: encode("combat_action", %{op: :choose_cards, cards: cards})

  def encode_combat_action({:choose_scry_discards, cards}) when is_list(cards),
    do: encode("combat_action", %{op: :choose_scry_discards, cards: cards})

  def encode_combat_action({:choose_shiv_overflow, targets}) when is_list(targets),
    do: encode("combat_action", %{op: :choose_shiv_overflow, targets: targets})

  def encode_combat_action({:use_shiv, target}) when is_binary(target),
    do: encode("combat_action", %{op: :use_shiv, target: target})

  def encode_combat_action({:use_relic, key}) when is_binary(key),
    do: encode("combat_action", %{op: :use_relic, key: key})

  def encode_combat_action({:activate_power, key}) when is_binary(key),
    do: encode("combat_action", %{op: :activate_power, key: key})

  def encode_combat_action({:choose_option, index}) when is_integer(index) and index >= 0,
    do: encode("combat_action", %{op: :choose_option, index: index})

  def encode_combat_action({:choose_player, target}) when is_binary(target),
    do: encode("combat_action", %{op: :choose_player, target: target})

  def encode_combat_action({:choose_enemy, target}) when is_binary(target),
    do: encode("combat_action", %{op: :choose_enemy, target: target})

  def encode_combat_action({:choose_enemy, targets}) when is_list(targets) do
    unless length(targets) <= 1 and Enum.all?(targets, &is_binary/1),
      do: raise(ArgumentError, "invalid optional enemy selection")

    encode("combat_action", %{op: :choose_enemy, target: targets})
  end

  def encode_combat_action({:play, %Action{} = action}),
    do: encode("combat_action", %{op: :play, action: :json.decode(encode_action(action))})

  def decode_combat_action(json) do
    node = envelope!(json, "combat_action")

    case node["op"] do
      "use_relic" ->
        keys!(node, ["op", "key"])
        unless is_binary(node["key"]), do: raise(ArgumentError, "invalid relic activation key")
        {:use_relic, node["key"]}

      "activate_power" ->
        keys!(node, ["op", "key"])
        unless is_binary(node["key"]), do: raise(ArgumentError, "invalid Power activation key")
        {:activate_power, node["key"]}

      "lock_die" ->
        keys!(node, ["op"])
        :lock_die

      "face_row" ->
        keys!(node, ["op", "row"])
        {:face_row, nonnegative!(node["row"])}

      "die_control" ->
        keys!(node, ["op", "id", "choice"])

        unless is_binary(node["id"]) and (node["choice"] == :null or node["choice"] in 1..6),
          do: raise(ArgumentError, "invalid die-control action")

        {:die_control, node["id"], nullable(node["choice"])}

      op when op in ["discard_potion", "skip_potion_offer", "claim_potion_offer"] ->
        keys!(node, ["op", "index"])

        {enum!(op, [:discard_potion, :skip_potion_offer, :claim_potion_offer]),
         nonnegative!(node["index"])}

      "use_potion" ->
        keys!(node, ["op", "index"])
        {:use_potion, nonnegative!(node["index"])}

      "use_miracle" ->
        keys!(node, ["op"])
        :use_miracle

      "end_turn" ->
        keys!(node, ["op"])
        :end_turn

      "reaction" ->
        keys!(node, ["op", "id"])
        {:reaction, nonnegative!(node["id"])}

      "discard" ->
        keys!(node, ["op", "copy"])
        unless is_binary(node["copy"]), do: raise(ArgumentError, "invalid discard copy")
        {:discard, node["copy"]}

      op when op in ["choose_cards", "choose_scry_discards"] ->
        keys!(node, ["op", "cards"])
        cards = node["cards"]

        unless is_list(cards) and Enum.all?(cards, &is_binary/1) and
                 length(Enum.uniq(cards)) == length(cards),
               do: raise(ArgumentError, "invalid selected copies")

        {enum!(op, [:choose_cards, :choose_scry_discards]), cards}

      "choose_shiv_overflow" ->
        keys!(node, ["op", "targets"])
        targets = node["targets"]

        unless is_list(targets) and length(targets) <= 1 and Enum.all?(targets, &is_binary/1),
          do: raise(ArgumentError, "invalid Shiv overflow target")

        {:choose_shiv_overflow, targets}

      "choose_option" ->
        keys!(node, ["op", "index"])
        {:choose_option, nonnegative!(node["index"])}

      "choose_player" ->
        keys!(node, ["op", "target"])
        unless is_binary(node["target"]), do: raise(ArgumentError, "invalid selected player")
        {:choose_player, node["target"]}

      "choose_enemy" ->
        keys!(node, ["op", "target"])

        unless is_binary(node["target"]) or
                 (is_list(node["target"]) and length(node["target"]) <= 1 and
                    Enum.all?(node["target"], &is_binary/1)),
               do: raise(ArgumentError, "invalid selected enemy")

        {:choose_enemy, node["target"]}

      "use_shiv" ->
        keys!(node, ["op", "target"])
        unless is_binary(node["target"]), do: raise(ArgumentError, "invalid Shiv target")
        {:use_shiv, node["target"]}

      "play" ->
        keys!(node, ["op", "action"])
        {:play, node["action"] |> canonical() |> IO.iodata_to_binary() |> decode_action()}

      _ ->
        raise ArgumentError, "unknown combat action"
    end
  end

  @doc "Complete simulator state for trusted workers and replay tests, never a model observation."
  def encode_state(%State{} = state) do
    encode(
      "state",
      %{
        card_instances:
          Map.new(state.card_instances, fn {copy, card} -> {copy, card_data(card)} end),
        next_card_instance: state.next_card_instance,
        card_copies: state.card_copies,
        card_play_snapshots:
          Map.new(state.card_play_snapshots, fn {copy, entry} ->
            {copy,
             %{
               owner: entry.owner,
               entered: entry.entered,
               fixed_zero: entry.fixed_zero,
               card: card_data(entry.card),
               x_energy: Quantity.mechanics(Quantity.literal(:energy, entry.x_energy))
             }}
          end),
        card_history:
          Enum.map(state.card_history, fn entry ->
            entry
            |> Map.update!(:card, &card_data/1)
            |> Map.update!(:x_energy, &Quantity.mechanics(Quantity.literal(:energy, &1)))
          end),
        play_stack: state.play_stack,
        next_card_history: state.next_card_history,
        card_attachments:
          Map.new(state.card_attachments, fn {card, entry} ->
            {card,
             entry
             |> Map.update!(:power, &worker_data/1)
             |> Map.update!(:damage, &Quantity.mechanics(Quantity.literal(:damage, &1)))}
          end),
        next_card_attachment: state.next_card_attachment,
        hp_loss_guards: state.hp_loss_guards,
        actors: Map.new(state.actors, fn {id, actor} -> {id, Map.from_struct(actor)} end),
        stances: state.stances,
        shivs: state.shivs,
        poison: state.poison,
        enemy_layout: EnemyLayout.observe(state),
        enemy_intents: Map.new(state.enemy_intents, fn {id, rule} -> {id, worker_data(rule)} end),
        summons:
          Map.new(state.summons, fn {id, entry} ->
            {id, Map.update!(entry, :definition, &enemy_definition_data/1)}
          end),
        summon_pools: state.summon_pools,
        next_summon: state.next_summon,
        death_arrivals:
          Map.new(state.death_arrivals, fn {id, rules} -> {id, worker_data(rules)} end),
        enemy_jumps: state.enemy_jumps,
        escaped: state.escaped,
        regrowing: Map.new(state.regrowing, fn {owner, power} -> {owner, worker_data(power)} end),
        rng: state.rng.state,
        zones: Map.new(state.zones, fn {id, zones} -> {id, Map.from_struct(zones)} end),
        reactions: reaction_data(state.reactions),
        die: Die.observe(state.die),
        die_controls:
          Map.new(state.die_controls, fn {id, control} -> {id, DieControl.mechanics(control)} end),
        die_control_uses: state.die_control_uses,
        potion_deck: if(state.potion_deck, do: Enum.map(state.potion_deck, &worker_data/1)),
        potion_offers:
          Map.new(state.potion_offers, fn {owner, offers} ->
            {owner, Enum.map(offers, &worker_data/1)}
          end),
        run_item_request: if(state.run_item_request, do: worker_data(state.run_item_request)),
        potions:
          Map.new(state.potions, fn {owner, inventory} ->
            {owner, %{limit: inventory.limit, items: Enum.map(inventory.items, &worker_data/1)}}
          end),
        pending_choice: choice_data(state.pending_choice),
        reaction_continuations:
          Enum.map(state.reaction_continuations, fn frame ->
            %{
              body: worker_data(frame.body),
              combat: frame.combat,
              catalog:
                if(frame.catalog, do: :json.decode(encode_catalog(frame.catalog)), else: nil)
            }
          end),
        turn_stats:
          Map.new(state.turn_stats, fn {id, stats} ->
            encoded =
              stats
              |> Map.from_struct()
              |> then(fn map ->
                if map.leftover_block == 0, do: Map.delete(map, :leftover_block), else: map
              end)

            {id, encoded}
          end),
        combat_stats:
          Map.new(state.combat_stats, fn {id, stats} ->
            encoded =
              stats
              |> Map.from_struct()
              |> then(fn map ->
                if map.shuffles == 0, do: Map.delete(map, :shuffles), else: map
              end)

            {id, encoded}
          end),
        powers:
          Map.new(state.powers, fn {owner, powers} ->
            {owner,
             Map.new(powers, fn {key, entry} ->
               {key,
                %{
                  definition: worker_data(entry.definition),
                  stacks: entry.stacks
                }}
             end)}
          end)
      }
      |> put_enemy_die_intents(state.enemy_die_intents)
    )
  end

  defp put_enemy_die_intents(data, intents) when map_size(intents) == 0, do: data

  defp put_enemy_die_intents(data, intents) do
    Map.put(
      data,
      :enemy_die_intents,
      Map.new(intents, fn {id, groups} ->
        {id, Enum.map(groups, &Map.update!(&1, :body, fn rule -> worker_data(rule) end))}
      end)
    )
  end

  def decode_state(json) do
    data =
      json
      |> envelope!("state")
      |> Map.put_new("hp_loss_guards", %{})
      |> Map.put_new("potions", %{})
      |> Map.put_new("potion_deck", :null)
      |> Map.put_new("potion_offers", %{})
      |> Map.put_new("run_item_request", :null)
      |> Map.put_new("enemy_die_intents", %{})
      |> Map.put_new("summons", %{})
      |> Map.put_new("summon_pools", %{})
      |> Map.put_new("next_summon", 1)
      |> Map.put_new("death_arrivals", %{})
      |> Map.put_new("enemy_jumps", %{})
      |> Map.put_new("regrowing", %{})
      |> Map.put_new("escaped", [])
      |> Map.put_new("play_stack", [])

    keys!(data, [
      "actors",
      "card_instances",
      "next_card_instance",
      "card_copies",
      "card_play_snapshots",
      "card_history",
      "play_stack",
      "next_card_history",
      "card_attachments",
      "next_card_attachment",
      "hp_loss_guards",
      "stances",
      "shivs",
      "poison",
      "enemy_layout",
      "enemy_intents",
      "enemy_die_intents",
      "summons",
      "summon_pools",
      "next_summon",
      "death_arrivals",
      "enemy_jumps",
      "regrowing",
      "escaped",
      "rng",
      "zones",
      "reactions",
      "die",
      "die_controls",
      "die_control_uses",
      "powers",
      "potions",
      "potion_deck",
      "potion_offers",
      "run_item_request",
      "pending_choice",
      "reaction_continuations",
      "turn_stats",
      "combat_stats"
    ])

    actors =
      Map.new(data["actors"], fn {id, fields} ->
        fields =
          fields
          |> Map.put_new("orb_slots", 0)
          |> Map.put_new("orbs", [])
          |> Map.put_new("orb_board", :null)
          |> Map.put_new("enemy_traits", [])

        keys!(fields, [
          "role",
          "enemy_traits",
          "miracles",
          "orb_board",
          "orb_slots",
          "orbs",
          "hp",
          "max_hp",
          "hp_lost_this_turn",
          "hp_loss_cap_remaining",
          "block",
          "energy",
          "gold",
          "strength",
          "weak",
          "vulnerable"
        ])

        actor =
          Actor.new(enum!(fields["role"], [:player, :enemy]), fields["hp"], fields["max_hp"],
            enemy_traits: Enum.map(fields["enemy_traits"], &enum!(&1, Actor.enemy_traits())),
            block: fields["block"],
            hp_lost_this_turn: fields["hp_lost_this_turn"],
            hp_loss_cap_remaining: nullable(fields["hp_loss_cap_remaining"]),
            energy: fields["energy"],
            gold: fields["gold"],
            miracles: fields["miracles"],
            orb_board:
              if(fields["orb_board"] == :null,
                do: nil,
                else: enum!(fields["orb_board"], [:defect, :prismatic])
              ),
            orb_slots: fields["orb_slots"],
            orbs: Enum.map(fields["orbs"], &enum!(&1, [:lightning, :frost, :dark])),
            strength: fields["strength"],
            weak: fields["weak"],
            vulnerable: fields["vulnerable"]
          )

        {id, actor}
      end)

    seed = data["rng"]

    unless is_integer(seed) and seed >= 0 and seed < 18_446_744_073_709_551_616,
      do: raise(ArgumentError, "invalid RNG state")

    state =
      Enum.reduce(data["zones"], State.new(actors, seed), fn {id, fields}, state ->
        keys!(fields, Enum.map(@zone_fields, &Atom.to_string/1))
        zones = Zones.new(Enum.map(@zone_fields, &{&1, Map.fetch!(fields, Atom.to_string(&1))}))
        State.put_zones(state, id, zones)
      end)

    unless is_map(data["stances"]) and
             Enum.sort(Map.keys(data["stances"])) == Enum.sort(Map.keys(state.stances)),
           do: raise(ArgumentError, "stances must cover exactly the player actors")

    state =
      Enum.reduce(data["stances"], state, fn {owner, stance}, current ->
        State.put_stance(current, owner, enum!(stance, Stance.values()))
      end)

    state = Shivs.validate_state!(%{state | shivs: data["shivs"]})

    layout = Map.put_new(data["enemy_layout"], "player_rows", %{})

    layout =
      if Map.has_key?(layout, "boss") and not Map.has_key?(layout, "bosses") do
        {boss, rest} = Map.pop(layout, "boss")
        Map.put(rest, "bosses", List.wrap(nullable(boss)))
      else
        layout
      end

    keys!(layout, ["rows", "bosses", "player_rows"])

    state = %{
      state
      | enemy_layout:
          EnemyLayout.validate!(
            %EnemyLayout{
              rows: layout["rows"],
              bosses: layout["bosses"],
              player_rows: layout["player_rows"]
            },
            actors
          )
    }

    die = data["die"]
    keys!(die, ["face", "initial", "locked", "pending"])

    die =
      Die.validate!(%Die{
        face: nullable(die["face"]),
        initial: nullable(die["initial"]),
        locked: die["locked"],
        pending: nullable(die["pending"])
      })

    controls = Map.new(data["die_controls"], fn {id, control} -> {id, die_control!(control)} end)

    DieControl.validate_state!(%{
      state
      | reactions: reactions!(data["reactions"]),
        card_instances:
          Map.new(data["card_instances"], fn {copy, card} -> {copy, card!(card)} end),
        next_card_instance: data["next_card_instance"],
        card_copies:
          Map.new(data["card_copies"], fn {copy, entry} ->
            if Map.has_key?(entry, "history") do
              keys!(entry, ["owner", "source", "history"])

              {copy,
               %{
                 owner: entry["owner"],
                 source: nullable(entry["source"]),
                 history: entry["history"]
               }}
            else
              keys!(entry, ["owner", "source"])
              {copy, %{owner: entry["owner"], source: entry["source"]}}
            end
          end),
        card_play_snapshots:
          Map.new(data["card_play_snapshots"], fn {copy, entry} ->
            entry = Map.put_new(entry, "fixed_zero", false)
            keys!(entry, ["owner", "card", "x_energy", "entered", "fixed_zero"])
            %Quantity{unit: :energy, expression: {:literal, x}} = quantity!(entry["x_energy"])

            {copy,
             %{
               owner: entry["owner"],
               card: card!(entry["card"]),
               x_energy: x,
               entered: entry["entered"],
               fixed_zero: entry["fixed_zero"]
             }}
          end),
        card_history:
          Enum.map(data["card_history"], fn entry ->
            entry = Map.put_new(entry, "fixed_zero", false)
            keys!(entry, ["id", "owner", "source", "card", "x_energy", "fixed_zero"])
            %Quantity{unit: :energy, expression: {:literal, x}} = quantity!(entry["x_energy"])

            %{
              id: entry["id"],
              owner: entry["owner"],
              source: nullable(entry["source"]),
              x_energy: x,
              fixed_zero: entry["fixed_zero"],
              card: card!(entry["card"])
            }
          end),
        next_card_history: data["next_card_history"],
        play_stack:
          Enum.map(data["play_stack"], fn entry ->
            entry = Map.put_new(entry, "retaliations", %{})
            keys!(entry, ["owner", "copy", "kind", "retaliations"])

            %{
              owner: entry["owner"],
              copy: nullable(entry["copy"]),
              kind: enum!(entry["kind"], CardFilter.kinds()),
              retaliations: entry["retaliations"]
            }
          end),
        card_attachments:
          Map.new(data["card_attachments"], fn {card, entry} ->
            keys!(entry, ["id", "owner", "target", "phase", "power", "damage"])
            %Quantity{unit: :damage, expression: {:literal, damage}} = quantity!(entry["damage"])

            {card,
             %{
               id: entry["id"],
               owner: entry["owner"],
               target: entry["target"],
               phase: enum!(entry["phase"], [:reserved, :attached, :released]),
               power: power!(entry["power"]),
               damage: damage
             }}
          end),
        next_card_attachment: data["next_card_attachment"],
        hp_loss_guards:
          Map.new(data["hp_loss_guards"], fn {owner, guards} ->
            {owner,
             Enum.map(guards, fn guard ->
               keys!(guard, ["card", "remaining"])
               %{card: guard["card"], remaining: guard["remaining"]}
             end)}
          end),
        enemy_intents: Map.new(data["enemy_intents"], fn {id, rule} -> {id, rule!(rule)} end),
        enemy_die_intents:
          Map.new(data["enemy_die_intents"], fn {id, groups} ->
            {id,
             Enum.map(groups, fn group ->
               keys!(group, ["faces", "body"])
               %{faces: group["faces"], body: rule!(group["body"])}
             end)}
          end),
        summons:
          Map.new(data["summons"], fn {id, entry} ->
            keys!(entry, ["definition", "owner", "group", "placement", "index"])

            {id,
             %{
               definition: enemy_definition!(entry["definition"]),
               owner: entry["owner"],
               group: nullable(entry["group"]),
               placement: enum!(entry["placement"], [:left, :right]),
               index: entry["index"]
             }}
          end),
        summon_pools: data["summon_pools"],
        next_summon: data["next_summon"],
        death_arrivals:
          Map.new(data["death_arrivals"], fn {id, rules} -> {id, Enum.map(rules, &rule!/1)} end),
        enemy_jumps: data["enemy_jumps"],
        escaped: data["escaped"],
        regrowing: Map.new(data["regrowing"], fn {owner, power} -> {owner, power!(power)} end),
        poison: data["poison"],
        die: die,
        die_controls: controls,
        die_control_uses: usage!(data["die_control_uses"]),
        pending_choice: choice!(data["pending_choice"]),
        reaction_continuations:
          Enum.map(data["reaction_continuations"], fn frame ->
            keys!(frame, ["body", "combat", "catalog"])

            unless is_boolean(frame["combat"]),
              do: raise(ArgumentError, "invalid reaction continuation mode")

            %{
              body: rule!(frame["body"]),
              combat: frame["combat"],
              catalog:
                if(frame["catalog"] == :null,
                  do: nil,
                  else: decode_catalog(IO.iodata_to_binary(canonical(frame["catalog"])))
                )
            }
          end),
        turn_stats:
          Map.new(data["turn_stats"], fn {actor, fields} ->
            _ = State.actor!(state, actor)
            optional = if Map.has_key?(fields, "leftover_block"), do: ["leftover_block"], else: []

            required =
              TurnStats.fields()
              |> Enum.reject(&(&1 == :leftover_block))
              |> Enum.map(&Atom.to_string/1)

            keys!(fields, required ++ optional)

            {actor,
             TurnStats.new(
               Enum.map(TurnStats.fields(), &{&1, Map.get(fields, Atom.to_string(&1), 0)})
             )}
          end),
        combat_stats:
          Map.new(data["combat_stats"], fn {actor, fields} ->
            _ = State.actor!(state, actor)
            optional = if Map.has_key?(fields, "shuffles"), do: ["shuffles"], else: []
            keys!(fields, ["hp_lost", "rounds_started"] ++ optional)

            {actor,
             CombatStats.new(
               Enum.map(CombatStats.fields(), &{&1, Map.get(fields, Atom.to_string(&1), 0)})
             )}
          end),
        powers:
          Map.new(data["powers"], fn {owner, powers} ->
            _ = State.actor!(state, owner)

            {owner,
             Map.new(powers, fn {key, entry} ->
               keys!(entry, ["definition", "stacks"])
               definition = power!(entry["definition"])

               unless definition.key == key and is_integer(entry["stacks"]) and
                        (entry["stacks"] > 0 or
                           (entry["stacks"] == 0 and
                              PowerRestriction.budget?(definition.restriction))),
                      do: raise(ArgumentError, "invalid Power stack state")

               {key, %{definition: definition, stacks: entry["stacks"]}}
             end)}
          end)
    })
    |> Catalog.validate_instances!()
    |> Spire.CardHistory.validate_state!()
    |> Spire.AttackPlay.validate_state!()
    |> Spire.CardAttachment.validate_state!()
    |> HpLossGuard.validate_state!()
    |> Spire.CardCopy.validate_state!()
    |> Spire.EnemyIntent.validate_state!()
    |> Spire.Summon.validate_state!()
    |> Spire.EnemyArrival.validate_state!()
    |> Spire.EnemyRecovery.validate_state!()
    |> Spire.EnemyRegrowth.validate_state!()
    |> Spire.EnemyEscape.validate_state!()
    |> PowerChange.validate_state!()
    |> Poison.validate_state!()
    |> Stance.validate_state!()
    |> Orbs.validate_state!()
    |> Choices.validate_state!()
    |> decode_potion_inventories(data["potions"])
    |> decode_potion_rewards(data["potion_deck"], data["potion_offers"])
    |> decode_run_item_request(data["run_item_request"])
  end

  defp decode_potion_inventories(state, inventories) do
    Enum.reduce(inventories, state, fn {owner, inventory}, current ->
      keys!(inventory, ["limit", "items"])
      items = Enum.map(inventory["items"], &potion!/1)
      PotionInventory.put(current, owner, PotionInventory.new(items, inventory["limit"]))
    end)
  end

  defp decode_run_item_request(state, :null), do: state

  defp decode_run_item_request(state, node) do
    %RunItemHandoff{owner: owner} = request = rule!(node)

    unless State.actor!(state, owner).role == :player and
             request.suspended_frames <= length(state.reaction_continuations),
           do: raise(ArgumentError, "invalid run item request")

    %{state | run_item_request: request}
  end

  defp decode_potion_rewards(state, deck, offers) do
    state =
      if deck == :null,
        do: state,
        else: PotionInventory.put_deck(state, Enum.map(deck, &potion!/1))

    offers =
      Map.new(offers, fn {owner, items} ->
        unless State.actor!(state, owner).role == :player and is_list(items) and items != [],
          do: raise(ArgumentError, "invalid potion offer")

        {owner, Enum.map(items, &potion!/1)}
      end)

    %{state | potion_offers: offers}
  end

  defp potion!(node) do
    node =
      node
      |> Map.put_new("die_control", :null)
      |> Map.put_new("outside_combat", false)
      |> Map.put_new("price", :null)

    keys!(node, ["key", "body", "lethal_revival", "die_control", "outside_combat", "price"])

    Potion.new(node["key"],
      body: if(node["body"] != :null, do: rule!(node["body"])),
      lethal_revival: if(node["lethal_revival"] != :null, do: quantity!(node["lethal_revival"])),
      die_control: if(node["die_control"] != :null, do: die_control!(node["die_control"])),
      outside_combat: node["outside_combat"],
      price: if(node["price"] != :null, do: quantity!(node["price"]))
    )
  end

  defp run_item_effect!(node) do
    keys!(node, ["op", "amount", "filter", "minimum"])
    op = enum!(node["op"], RunItemEffect.operations())
    %Quantity{unit: :count, expression: {:literal, minimum}} = quantity!(node["minimum"])
    amount = if node["amount"] != :null, do: quantity!(node["amount"])
    filter = if node["filter"] != :null, do: card_filter!(node["filter"])
    RunItemEffect.new(op, amount, minimum: minimum, filter: filter)
  end

  defp relic_data(relic) do
    relic
    |> worker_data()
    |> Map.put(:key, relic.key)
    |> Map.put(:stored_resource, relic.stored_resource)
  end

  defp relic!(node) do
    keys!(node, [
      "key",
      "abilities",
      "run_hooks",
      "price",
      "charges",
      "consume_on",
      "payment",
      "inventory_marker",
      "orb_board",
      "stored_resource",
      "die_control"
    ])

    hooks =
      Enum.map(node["run_hooks"], fn hook ->
        keys!(hook, ["event", "effects"])

        RunItemHook.new(
          enum!(hook["event"], RunItemHook.events()),
          Enum.map(hook["effects"], &run_rule!/1)
        )
      end)

    Relic.new(node["key"], power!(node["abilities"]),
      run_hooks: hooks,
      price: if(node["price"] != :null, do: quantity!(node["price"])),
      charges: if(node["charges"] != :null, do: quantity!(node["charges"])),
      consume_on:
        if(node["consume_on"] != :null,
          do: enum!(node["consume_on"], [:equip, :manual, :depletion])
        ),
      payment: node["payment"],
      inventory_marker: node["inventory_marker"],
      orb_board: if(node["orb_board"] != :null, do: enum!(node["orb_board"], [:prismatic])),
      stored_resource:
        if(node["stored_resource"] != :null,
          do: enum!(node["stored_resource"], [:shivs, :miracles])
        ),
      die_control: if(node["die_control"] != :null, do: die_control!(node["die_control"]))
    )
  end

  defp run_rule!(%{"minimum" => _} = node), do: run_item_effect!(node)
  defp run_rule!(node), do: rule!(node)

  defp run_queue_data({:discard_relic, source, relic}),
    do: %{op: :discard_relic, source: source, relic: relic_data(relic)}

  defp run_queue_data(rule), do: worker_data(rule)

  defp run_queue_rule!(%{"op" => "discard_relic"} = node) do
    keys!(node, ["op", "source", "relic"])
    {:discard_relic, enum!(node["source"], [:relic, :boss]), relic!(node["relic"])}
  end

  defp run_queue_rule!(node), do: run_rule!(node)

  defp run_reward_data(%Relic{} = relic), do: relic_data(relic)
  defp run_reward_data(%Card{} = card), do: card_data(card)
  defp run_reward_data(:golden_ticket), do: :golden_ticket

  defp run_reward!("golden_ticket", _kind), do: :golden_ticket
  defp run_reward!(node, kind) when kind in [:relic, :boss], do: relic!(node)
  defp run_reward!(node, _kind), do: card!(node)

  defp run_offer_data(nil), do: nil

  defp run_offer_data(%{kind: :purchase, item: %Relic{} = relic}),
    do: %{kind: :purchase, item: relic_data(relic)}

  defp run_offer_data(%{kind: :purchase, item: %Potion{} = potion}),
    do: %{kind: :purchase, item: worker_data(potion)}

  defp run_offer_data(%{cards: cards} = offer),
    do: %{offer | cards: Enum.map(cards, &run_reward_data/1)}

  defp run_offer_data(%{kind: :gold, amount: amount} = offer),
    do: %{offer | amount: worker_data(amount)}

  defp run_offer_data(offer), do: offer

  defp run_offer!(:null), do: nil

  defp run_offer!(%{"kind" => kind} = node)
       when kind in ["normal", "rare", "relic", "colorless", "boss"] do
    upgraded = Map.get(node, "upgraded")
    keys!(Map.delete(node, "upgraded"), ["kind", "cards", "sources", "packs", "size", "minimum"])
    kind = enum!(kind, [:normal, :rare, :relic, :colorless, :boss])

    sources =
      Enum.map(
        node["sources"],
        &enum!(&1, [:normal, :rare, :relic, :colorless, :boss] ++ RunItems.foreign_deck_kinds())
      )

    cards = Enum.map(node["cards"], &run_reward!(&1, kind))

    unless length(sources) == length(cards),
      do: raise(ArgumentError, "invalid physical reward sources")

    offer = %{
      kind: kind,
      cards: cards,
      sources: sources,
      packs: nonnegative!(node["packs"]),
      size: nonnegative!(node["size"]),
      minimum: nonnegative!(node["minimum"])
    }

    if upgraded, do: Map.put(offer, :upgraded, true), else: offer
  end

  defp run_offer!(%{"kind" => "cards"} = node) do
    keys!(node, ["kind", "op", "candidates", "minimum", "maximum"])

    %{
      kind: :cards,
      op: enum!(node["op"], [:upgrade_cards, :remove_cards, :transform_cards]),
      candidates: node["candidates"],
      minimum: nonnegative!(node["minimum"]),
      maximum: nonnegative!(node["maximum"])
    }
  end

  defp run_offer!(%{"kind" => "purchase", "item" => item} = node) do
    keys!(node, ["kind", "item"])

    %{
      kind: :purchase,
      item: if(Map.has_key?(item, "abilities"), do: relic!(item), else: potion!(item))
    }
  end

  defp run_offer!(%{"kind" => "purchase_deck"} = node) do
    keys!(node, ["kind", "decks"])
    %{kind: :purchase_deck, decks: Enum.map(node["decks"], &enum!(&1, [:potion, :relic]))}
  end

  defp run_offer!(%{"kind" => "event_die"} = node) do
    keys!(node, ["kind"])
    %{kind: :event_die}
  end

  defp run_offer!(%{"kind" => "gold"} = node) do
    keys!(node, ["kind", "amount"])
    %{kind: :gold, amount: quantity!(node["amount"])}
  end

  defp run_offer!(%{"kind" => "rooms"} = node) do
    keys!(node, ["kind", "targets"])
    %{kind: :rooms, targets: node["targets"]}
  end

  defp encode(kind, payload) do
    %{schema_version: @schema_version, kind: kind, payload: payload}
    |> data()
    |> canonical()
    |> IO.iodata_to_binary()
  end

  defp envelope!(json, kind) do
    document = :json.decode(json)
    keys!(document, ["schema_version", "kind", "payload"])

    unless document["schema_version"] === @schema_version and document["kind"] == kind,
      do: raise(ArgumentError, "unsupported schema version or document kind")

    document["payload"]
  end

  defp rule!(%{"op" => "sequence"} = node) do
    keys!(node, ["op", "effects"])
    Program.sequence(Enum.map(node["effects"], &rule!/1))
  end

  defp rule!(%{"op" => "reaction_checkpoint"} = node) do
    keys!(node, ["op", "wait_for"])

    unless node["wait_for"] == "all_pending_reactions",
      do: raise(ArgumentError, "invalid reaction checkpoint")

    Program.reaction_checkpoint()
  end

  defp rule!(%{"op" => op} = node)
       when op in [
              "evoke_orb",
              "remove_orb",
              "orb_evoke",
              "channel_orb",
              "place_orb",
              "gain_orb_slots",
              "remove_all_orbs",
              "recurse_orb",
              "repeat_orb_passive",
              "orb_passive"
            ] do
    keys!(node, ["op", "owner", "orb", "count"])
    type = if node["orb"] == :null, do: nil, else: enum!(node["orb"], Orbs.types())
    Orbs.new(enum!(op, Orbs.operations()), target!(node["owner"]), type, quantity!(node["count"]))
  end

  defp rule!(%{"op" => op} = node)
       when op in ["on_discard_top_cost", "recover_discard_cost", "exhaust_for_energy"] do
    keys!(node, ["op", "owner", "cost", "card", "body", "otherwise"])

    CardEconomy.new(
      enum!(op, [:on_discard_top_cost, :recover_discard_cost, :exhaust_for_energy]),
      target!(node["owner"]),
      cost: if(node["cost"] != :null, do: quantity!(node["cost"])),
      card: if(node["card"] != :null, do: card_ref!(node["card"])),
      body: if(node["body"] != :null, do: rule!(node["body"])),
      otherwise: if(node["otherwise"] != :null, do: rule!(node["otherwise"]))
    )
  end

  defp rule!(%{"op" => "guard_hp_loss"} = node) do
    keys!(node, ["op", "owner", "card", "count", "scope", "on_depletion"])

    unless node["scope"] == "any_hp_loss" and node["on_depletion"] == "exhaust_source",
      do: raise(ArgumentError, "invalid HP-loss guard policy")

    HpLossGuard.new(target!(node["owner"]), card_ref!(node["card"]), quantity!(node["count"]))
  end

  defp rule!(%{"op" => "change_stance"} = node) do
    keys!(node, ["op", "owner", "stance"])
    stance = enum!(node["stance"]["stance"], Stance.values())
    expected = Stance.mechanics(stance) |> canonical() |> IO.iodata_to_binary() |> :json.decode()
    unless node["stance"] == expected, do: raise(ArgumentError, "incorrect shared stance rules")
    StanceChange.new(target!(node["owner"]), stance)
  end

  defp rule!(%{"op" => "defer"} = node) do
    keys!(node, ["op", "lifetime", "trigger"])
    _ = enum!(node["lifetime"], [:once])
    Deferred.new(trigger!(node["trigger"]))
  end

  defp rule!(%{"op" => op} = node)
       when op in ["selected_hits", "selected_hit", "finish_selected_hits"] do
    {totals, node} = Map.pop(node, "damage_totals", %{})
    keys!(node, ["op", "source", "target", "amounts", "modifiers", "vulnerability", "cleanup"])

    unless node["cleanup"] == "once_per_attack",
      do: raise(ArgumentError, "invalid selected-hit cleanup")

    modifiers =
      if node["modifiers"] == :null do
        nil
      else
        m = node["modifiers"]
        keys!(m, ["strength", "weak", "stance_bonus", "power_bonus"])

        literal = fn field, unit ->
          case quantity!(m[field]) do
            %Quantity{unit: ^unit, expression: {:literal, value}} -> value
            _ -> raise ArgumentError, "hit snapshots require typed literal quantities"
          end
        end

        %{
          strength: literal.("strength", :strength),
          weak: m["weak"],
          stance_bonus: literal.("stance_bonus", :damage),
          power_bonus: literal.("power_bonus", :damage)
        }
      end

    Spire.SelectedHits.restore(
      enum!(op, [:selected_hits, :selected_hit, :finish_selected_hits]),
      target!(node["source"]),
      if(node["target"] == :null, do: nil, else: target!(node["target"])),
      Enum.map(node["amounts"], &quantity!/1),
      modifiers,
      node["vulnerability"],
      Map.new(totals, fn {target, hp} ->
        case quantity!(hp) do
          %Quantity{unit: :hp, expression: {:literal, amount}} -> {target, amount}
          _ -> raise ArgumentError, "invalid selected-hit HP damage"
        end
      end)
    )
  end

  defp rule!(%{"op" => "on_hit_defeat"} = node) do
    keys!(node, ["op", "hit", "bonus", "eligibility", "eligibility_timing", "reward_timing"])

    unless node["eligibility_timing"] == "before_hit" and node["reward_timing"] == "same_hit",
      do: raise(ArgumentError, "invalid defeat bonus timing")

    Spire.DefeatBonus.from_hit(
      rule!(node["hit"]),
      rule!(node["bonus"]),
      condition!(node["eligibility"])
    )
  end

  defp rule!(%{"op" => "run_item_handoff"} = node) do
    {frames, node} = Map.pop(node, "suspended_frames", 0)
    keys!(node, ["op", "owner", "effect"])

    unless is_integer(frames) and frames >= 0,
      do: raise(ArgumentError, "invalid handoff frame count")

    rule = RunItemHandoff.new(target!(node["owner"]), run_item_effect!(node["effect"]))
    %{rule | suspended_frames: frames}
  end

  defp rule!(%{"op" => "offer_potions"} = node) do
    keys!(node, ["op", "owner", "count", "from"])

    unless node["from"] == "hidden_potion_deck",
      do: raise(ArgumentError, "invalid potion reward source")

    PotionReward.new(target!(node["owner"]), quantity!(node["count"]))
  end

  defp rule!(%{"op" => "copy_die_relic_ability"} = node) do
    keys!(node, ["op", "owner", "faces", "fallback", "scope"])

    unless node["scope"] == "owned_noncopier_die_abilities",
      do: raise(ArgumentError, "invalid die ability copy scope")

    faces =
      Enum.map(node["faces"], fn amount ->
        %Quantity{unit: :die_face, expression: {:literal, face}} = quantity!(amount)
        face
      end)

    DieAbilityCopy.new(target!(node["owner"]), faces, rule!(node["fallback"]))
  end

  defp rule!(%{"op" => "draw_and_play"} = node) do
    keys!(node, ["op", "owner", "count", "drawn", "timing", "energy"])

    unless node["timing"] == "choose_each_after_previous_play" and
             quantity!(node["energy"]) == Quantity.literal(:energy, 0),
           do: raise(ArgumentError, "invalid draw-and-play policy")

    DrawAndPlay.new(target!(node["owner"]), quantity!(node["count"]), nullable(node["drawn"]))
  end

  defp rule!(%{"op" => "draw_branch"} = node) do
    keys!(node, [
      "op",
      "owner",
      "count",
      "filter",
      "matched",
      "unmatched",
      "examines",
      "timing",
      "matched_card_binding"
    ])

    unless quantity!(node["count"]) == Quantity.literal(:count, 1) and
             node["examines"] == "actually_drawn_card" and node["matched_card_binding"] == "drawn" and
             node["timing"] == "after_mandatory_draw_callback",
           do: raise(ArgumentError, "invalid draw branch semantics")

    Spire.DrawBranch.new(
      target!(node["owner"]),
      card_filter!(node["filter"]),
      rule!(node["matched"]),
      rule!(node["unmatched"])
    )
  end

  defp rule!(%{"op" => "timed_power"} = node) do
    keys!(node, [
      "op",
      "owner",
      "power",
      "remaining",
      "unit",
      "activation",
      "expiry",
      "instances",
      "tick"
    ])

    unless node["unit"] == "rounds" and node["instances"] == "independent" and
             node["tick"] == "chosen_ability_resolution",
           do: raise(ArgumentError, "invalid timed Power lifecycle")

    Spire.TimedPower.new(
      target!(node["owner"]),
      power!(node["power"]),
      quantity!(node["remaining"]),
      rule!(node["expiry"]),
      enum!(node["activation"], [:each_tick, :expiry_only, :except_final])
    )
  end

  defp rule!(%{"op" => "proc_poison"} = node) do
    expected =
      Poison.mechanics(Poison.proc()) |> canonical() |> IO.iodata_to_binary() |> :json.decode()

    unless node == expected, do: raise(ArgumentError, "invalid Poison HP-loss rule")
    Poison.proc()
  end

  defp rule!(%{"op" => "virtual_attack"} = node) do
    keys!(node, [
      "op",
      "owner",
      "body",
      "history",
      "attack_plays",
      "card_plays",
      "spends_card_budget"
    ])

    expected_one =
      Quantity.mechanics(Quantity.literal(:count, 1))
      |> canonical()
      |> IO.iodata_to_binary()
      |> :json.decode()

    expected_zero =
      Quantity.mechanics(Quantity.literal(:count, 0))
      |> canonical()
      |> IO.iodata_to_binary()
      |> :json.decode()

    unless node["attack_plays"] == expected_one and node["card_plays"] == expected_zero and
             node["spends_card_budget"] == false,
           do: raise(ArgumentError, "incorrect non-card Attack lifecycle")

    VirtualAttack.new(
      target!(node["owner"]),
      rule!(node["body"]),
      if(node["history"] == :null, do: nil, else: card!(node["history"]))
    )
  end

  defp rule!(%{"op" => op} = node) when op in ["gain_shivs", "shiv_overflow"] do
    keys!(node, ["op", "owner", "count", "capacity", "overflow"])
    count = quantity!(node["count"])

    rule =
      if op == "gain_shivs",
        do: Shivs.gain(target!(node["owner"]), count),
        else:
          (case count do
             %Quantity{unit: :count, expression: {:literal, n}} when n > 0 ->
               Shivs.overflow(target!(node["owner"]), n)

             _ ->
               raise ArgumentError, "invalid Shiv overflow count"
           end)

    expected = Shivs.mechanics(rule) |> canonical() |> IO.iodata_to_binary() |> :json.decode()
    unless node == expected, do: raise(ArgumentError, "incorrect Shiv capacity or overflow rule")
    rule
  end

  defp rule!(%{"op" => op} = node) when op in ["use_shiv", "use_excess_shiv"] do
    keys!(node, ["op", "owner", "target", "bonus_damage", "attack", "history", "tokens_spent"])
    owner = target!(node["owner"])
    target = target!(node["target"])

    rule =
      if op == "use_shiv",
        do: Shivs.use(owner, target, quantity!(node["bonus_damage"])),
        else: Shivs.use_excess(owner, target, quantity!(node["bonus_damage"]))

    expected = Shivs.mechanics(rule) |> canonical() |> IO.iodata_to_binary() |> :json.decode()
    unless node == expected, do: raise(ArgumentError, "incorrect Shiv Attack or spending rule")
    rule
  end

  defp rule!(%{"op" => "finish_virtual_attack"} = node) do
    keys!(node, ["op", "owner"])
    VirtualAttack.finish(target!(node["owner"]))
  end

  defp rule!(%{"op" => "resume_original_card"} = node) do
    keys!(node, [
      "op",
      "owner",
      "card",
      "target",
      "body",
      "x_energy",
      "retained_last_turn",
      "manual_play"
    ])

    %Quantity{unit: :energy, expression: {:literal, x}} = quantity!(node["x_energy"])

    %Quantity{unit: :count, expression: {:literal, retained}} =
      quantity!(node["retained_last_turn"])

    %Quantity{unit: :count, expression: {:literal, manual}} = quantity!(node["manual_play"])

    Spire.CardReplay.new(
      target!(node["owner"]),
      card_ref!(node["card"]),
      if(node["target"] == :null, do: nil, else: target!(node["target"])),
      rule!(node["body"]),
      x,
      retained,
      manual
    )
  end

  defp rule!(%{"op" => "attach_card"} = node) do
    keys!(node, [
      "op",
      "owner",
      "card",
      "target",
      "power",
      "damage",
      "uniqueness",
      "copy_marker",
      "terminal_cleanup"
    ])

    unless node["uniqueness"] == "combat_per_definition" and
             node["copy_marker"] == "physical_source" and
             node["terminal_cleanup"] == "discard_without_damage",
           do: raise(ArgumentError, "invalid physical attachment policy")

    Spire.CardAttachment.new(
      target!(node["owner"]),
      card_ref!(node["card"]),
      target!(node["target"]),
      power!(node["power"]),
      quantity!(node["damage"])
    )
  end

  defp rule!(%{"op" => "release_card_attachment"} = node) do
    keys!(node, ["op", "owner", "card", "destination"])

    unless node["destination"] == "discard",
      do: raise(ArgumentError, "invalid attachment release destination")

    Spire.CardAttachment.release(target!(node["owner"]), card_ref!(node["card"]))
  end

  defp rule!(%{"op" => "gain_card_from_supply"} = node) do
    keys!(node, [
      "op",
      "owner",
      "template",
      "count",
      "source",
      "destination",
      "matching",
      "insufficient_supply"
    ])

    rule =
      Spire.CardSupply.new(
        target!(node["owner"]),
        card!(node["template"]),
        quantity!(node["count"]),
        enum!(node["destination"], [:draw_top, :discard])
      )

    # Older development checkpoints described all supply matching structurally.
    matching = rule |> Spire.CardSupply.mechanics() |> Map.fetch!(:matching) |> Atom.to_string()

    unless node["source"] == "shared_physical_supply" and
             node["matching"] in ["immutable_mechanics", matching] and
             node["insufficient_supply"] == "take_available",
           do: raise(ArgumentError, "invalid physical supply policy")

    rule
  end

  defp rule!(%{"op" => "enemy_escape"} = node) do
    keys!(node, ["op", "owner", "row_player", "defeat"])
    unless node["defeat"] == false, do: raise(ArgumentError, "escape is not defeat")
    Spire.EnemyEscape.new(target!(node["owner"]), target!(node["row_player"]))
  end

  defp rule!(%{"op" => "summon_enemy"} = node) do
    node =
      node
      |> Map.put_new("hidden_roster", false)
      |> Map.put_new("inherit_boss", false)
      |> Map.put_new("on_arrival", :null)

    keys!(node, [
      "op",
      "owner",
      "roster",
      "count",
      "limit",
      "placement",
      "selection",
      "group",
      "pool",
      "hidden_roster",
      "inherit_boss",
      "on_arrival"
    ])

    pool = nullable(node["pool"])
    expected_selection = if pool, do: "draw_without_replacement", else: "ordered"

    unless node["selection"] == expected_selection,
      do: raise(ArgumentError, "invalid summon selection")

    limit =
      case node["limit"] do
        :null ->
          nil

        quantity ->
          case quantity!(quantity) do
            %Quantity{unit: :count, expression: {:literal, amount}} -> amount
            _ -> raise ArgumentError, "invalid summon limit"
          end
      end

    Spire.Summon.new(
      target!(node["owner"]),
      Enum.map(node["roster"], &enemy_definition!/1),
      quantity!(node["count"]),
      limit: limit,
      group: nullable(node["group"]),
      pool: pool,
      hidden_roster: node["hidden_roster"],
      inherit_boss: node["inherit_boss"],
      on_arrival: if(node["on_arrival"] == :null, do: nil, else: rule!(node["on_arrival"])),
      placement: enum!(node["placement"], [:left, :right])
    )
  end

  defp rule!(%{"op" => "record_card_body_start"} = node) do
    keys!(node, ["op", "owner", "card"])
    Spire.CardHistory.body_start(target!(node["owner"]), card_ref!(node["card"]))
  end

  defp rule!(%{"op" => "copy_last_matching_history"} = node) do
    keys!(node, ["op", "owner", "cost", "target", "scope", "cost_rules", "eligibility"])

    unless node["scope"] == "any_player_this_turn" and
             node["cost_rules"] == "copying_player_current_cost" and
             card_filter!(node["eligibility"]) == CardFilter.history_copy_eligible(),
           do: raise(ArgumentError, "invalid history copy policy")

    Spire.HistoryCopy.new(
      target!(node["owner"]),
      quantity!(node["cost"]),
      if(node["target"] == :null, do: nil, else: target!(node["target"]))
    )
  end

  defp rule!(%{"op" => "play_history_card_copy"} = node) do
    keys!(node, [
      "op",
      "owner",
      "history_id",
      "target",
      "x_energy",
      "retained_last_turn",
      "eligibility",
      "energy_cost",
      "cleanup",
      "copies_cannot_be_copied"
    ])

    unless node["energy_cost"] == "free" and node["cleanup"] == "vanish" and
             node["copies_cannot_be_copied"] == true,
           do: raise(ArgumentError, "invalid history instance policy")

    Spire.CardCopy.history(target!(node["owner"]), node["history_id"],
      target: if(node["target"] == :null, do: nil, else: target!(node["target"])),
      x_energy: quantity!(node["x_energy"]),
      retained_last_turn: quantity!(node["retained_last_turn"]),
      eligibility: card_filter!(node["eligibility"])
    )
  end

  defp rule!(%{"op" => "play_card_copy"} = node) do
    keys!(node, [
      "op",
      "owner",
      "source",
      "target",
      "x_energy",
      "retained_last_turn",
      "eligibility",
      "energy_cost",
      "cleanup",
      "copies_cannot_be_copied"
    ])

    unless node["energy_cost"] == "free" and node["cleanup"] == "vanish" and
             node["copies_cannot_be_copied"] == true,
           do: raise(ArgumentError, "invalid copy policy")

    Spire.CardCopy.new(target!(node["owner"]), card_ref!(node["source"]),
      target: if(node["target"] == :null, do: nil, else: target!(node["target"])),
      x_energy: quantity!(node["x_energy"]),
      retained_last_turn: quantity!(node["retained_last_turn"]),
      eligibility: card_filter!(node["eligibility"])
    )
  end

  defp rule!(%{"op" => "finish_card_copy"} = node) do
    keys!(node, ["op", "owner", "copy", "kind"])

    Spire.CardCopy.finish(
      target!(node["owner"]),
      card_ref!(node["copy"]),
      enum!(node["kind"], [:attack, :skill])
    )
  end

  defp rule!(%{"op" => "autoplay_card"} = node) do
    keys!(node, [
      "op",
      "owner",
      "card",
      "from",
      "target",
      "body",
      "energy_cost",
      "cleanup",
      "on_skip",
      "copies"
    ])

    _ = enum!(node["energy_cost"], [:free])

    Autoplay.new(
      target!(node["owner"]),
      card_ref!(node["card"]),
      enum!(node["from"], [:hand, :draw, :discard, :exhaust, :scry, :playing]),
      target: if(node["target"] == :null, do: nil, else: target!(node["target"])),
      body: if(node["body"] == :null, do: nil, else: rule!(node["body"])),
      cleanup: enum!(node["cleanup"], [:normal, :exhaust_unless_power, :exhaust_after_play]),
      on_skip: enum!(node["on_skip"], [:leave, :discard]),
      copies:
        case quantity!(node["copies"]) do
          %Quantity{unit: :count, expression: {:literal, count}} -> count
          _ -> raise ArgumentError, "free-play copies must be a literal count"
        end
    )
  end

  defp rule!(%{"op" => "finish_scry_discards"} = node) do
    keys!(node, ["op", "owner", "cards"])
    FinishScry.new(target!(node["owner"]), Enum.map(node["cards"], &card_ref!/1))
  end

  defp rule!(%{"op" => "finish_card"} = node) do
    keys!(node, ["op", "owner", "card", "kind", "destination", "force_destination"])

    FinishCard.new(
      target!(node["owner"]),
      card_ref!(node["card"]),
      enum!(node["kind"], CardFilter.kinds()),
      enum!(node["destination"], [:draw, :discard, :exhaust, :powers]),
      node["force_destination"]
    )
  end

  defp rule!(%{"op" => "scry"} = node) do
    keys!(node, ["op", "owner", "count", "reshuffle", "remainder_order", "discard_limit"])

    unless node["reshuffle"] == false and node["remainder_order"] == "preserve" and
             node["discard_limit"] == "any_revealed",
           do: raise(ArgumentError, "incorrect shared Scry rules")

    Scry.new(target!(node["owner"]), quantity!(node["count"]))
  end

  defp rule!(%{"op" => "waive_card_cost"} = node) do
    keys!(node, ["op", "owner", "scope", "card", "expires"])

    unless node["expires"] == "leaving_hand_or_end_turn",
      do: raise(ArgumentError, "invalid free-card lifetime")

    case {node["scope"], node["card"]} do
      {"hand", :null} -> CardCostGrant.hand(target!(node["owner"]))
      {"card", card} -> CardCostGrant.new(target!(node["owner"]), card_ref!(card))
      _ -> raise ArgumentError, "invalid free-card scope"
    end
  end

  defp rule!(%{"op" => "discount_card_cost"} = node) do
    keys!(node, ["op", "owner", "scope", "card", "expires", "amount", "applies_to"])

    unless node["expires"] == "leaving_hand_or_end_turn" and node["applies_to"] == "fixed_costs",
      do: raise(ArgumentError, "invalid discount grant lifetime")

    owner = target!(node["owner"])
    amount = quantity!(node["amount"])

    case {node["scope"], node["card"]} do
      {"card", card} when is_map(card) or is_binary(card) ->
        CardCostGrant.discount(owner, card_ref!(card), amount)

      {"hand", :null} ->
        CardCostGrant.discount_hand(owner, amount)

      {"retained", :null} ->
        CardCostGrant.discount_retained(owner, amount)

      _ ->
        raise ArgumentError, "invalid discount grant scope"
    end
  end

  defp rule!(%{"op" => "retain_card"} = node) do
    keys!(node, ["op", "owner", "card", "expires"])
    _ = enum!(node["expires"], [:end_turn_discard])
    CardRetention.new(target!(node["owner"]), card_ref!(node["card"]))
  end

  defp rule!(%{"op" => "set_draw_blocked"} = node) do
    keys!(node, ["op", "owner", "blocked", "expires"])
    _ = enum!(node["expires"], [:next_turn_reset])
    DrawControl.new(target!(node["owner"]), node["blocked"])
  end

  defp rule!(%{"op" => "conditional"} = node) do
    keys!(node, ["op", "condition", "yes", "no"])
    Program.conditional(condition!(node["condition"]), rule!(node["yes"]), rule!(node["no"]))
  end

  defp rule!(%{"op" => "repeat"} = node) do
    keys!(node, ["op", "count", "body"])
    Program.repeat(quantity!(node["count"]), rule!(node["body"]))
  end

  defp rule!(%{"op" => "snapshot"} = node) do
    keys!(node, ["op", "quantity", "body"])
    Program.snapshot(quantity!(node["quantity"]), rule!(node["body"]))
  end

  defp rule!(%{"op" => "each_enemy"} = node) do
    keys!(node, ["op", "selection", "body", "order", "candidates", "skip_defeated"])

    unless node["order"] == "actor_id" and node["candidates"] == "living_on_entry" and
             node["skip_defeated"] == true,
           do: raise(ArgumentError, "invalid enemy iteration policy")

    Program.each_enemy(enemy_selection!(node["selection"]), rule!(node["body"]))
  end

  defp rule!(%{"op" => "transfer_all"} = node) do
    keys!(node, ["op", "owner", "from", "to", "reason", "timing", "filter", "order_by"])
    _ = enum!(node["timing"], [:simultaneous])

    Program.transfer_all(
      target!(node["owner"]),
      enum!(node["from"], [:hand, :draw, :discard, :exhaust]),
      enum!(node["to"], [:discard, :exhaust]),
      enum!(node["reason"], CardMove.reasons()),
      filter: card_filter!(node["filter"]),
      order_by: enum!(node["order_by"], [:source, :energy_desc])
    )
  end

  defp rule!(%{"op" => "hits"} = node) do
    keys!(node, ["op", "kind", "source", "targets", "amounts", "count"])

    Program.hits(
      target!(node["source"]),
      hit_targets!(node["targets"]),
      Enum.map(node["amounts"], &quantity!/1),
      quantity!(node["count"]),
      kind: enum!(node["kind"], [:ordinary, :shiv_token])
    )
  end

  defp rule!(%{"op" => "move_card"} = node) do
    keys!(node, ["op", "owner", "card", "from", "to", "reason"])

    CardMove.new(
      target!(node["owner"]),
      card_ref!(node["card"]),
      enum!(node["from"], CardMove.zones()),
      enum!(node["to"], CardMove.zones()),
      enum!(node["reason"], CardMove.reasons())
    )
  end

  defp rule!(%{"op" => op} = node) when op in ["apply_power", "remove_power"] do
    keys!(node, ["op", "owner", "power", "amount"])

    PowerChange.new(
      enum!(op, [:apply_power, :remove_power]),
      target!(node["owner"]),
      power!(node["power"]),
      quantity!(node["amount"])
    )
  end

  defp rule!(%{"op" => "shuffle_draw_pile"} = node) do
    keys!(node, ["op", "owner", "preserve_known_contents", "reveal_order"])

    unless node["preserve_known_contents"] == true and node["reveal_order"] == false,
      do: raise(ArgumentError, "invalid shuffle visibility policy")

    Spire.Shuffle.new(target!(node["owner"]))
  end

  defp rule!(%{"op" => "choose_cards"} = node) do
    keys!(node, [
      "op",
      "owner",
      "zone",
      "minimum",
      "maximum",
      "body",
      "filter",
      "timing",
      "after_selection",
      "condition",
      "order_by"
    ])

    ChooseCards.new(
      target!(node["owner"]),
      enum!(node["zone"], [:hand, :draw, :discard, :exhaust]),
      quantity!(node["minimum"]),
      quantity!(node["maximum"]),
      rule!(node["body"]),
      filter: card_filter!(node["filter"]),
      condition: condition!(node["condition"]),
      timing: enum!(node["timing"], [:ordered, :simultaneous]),
      order_by: enum!(node["order_by"], [:source, :energy_desc]),
      after_selection: rule!(node["after_selection"])
    )
  end

  defp rule!(%{"op" => "choose_option"} = node) do
    keys!(node, ["op", "owner", "options"])
    ChooseOption.new(target!(node["owner"]), Enum.map(node["options"], &rule!/1))
  end

  defp rule!(%{"op" => op} = node) when op in ["choose_player", "each_player"] do
    keys!(node, ["op", "owner", "body", "scope", "auto_single"])
    unless node["scope"] == "living_players", do: raise(ArgumentError, "invalid player scope")

    ChoosePlayer.new(target!(node["owner"]), rule!(node["body"]),
      auto_single: node["auto_single"],
      all: op == "each_player"
    )
  end

  defp rule!(%{"op" => "choose_enemy"} = node) do
    keys!(node, ["op", "owner", "scope", "body", "exclude", "optional", "if_none"])

    ChooseEnemy.new(
      target!(node["owner"]),
      enum!(node["scope"], [:enemy, :enemy_row]),
      rule!(node["body"]),
      exclude: Enum.map(node["exclude"], &target!/1),
      optional: node["optional"],
      if_none: rule!(node["if_none"])
    )
  end

  defp rule!(%{} = node) do
    selection = is_map(node["target"]) and Map.has_key?(node["target"], "scope")

    extra =
      cond do
        node["op"] == "reroll_enemy_die" -> ["scope", "retriggers_lock"]
        node["op"] == "damage" and Map.has_key?(node, "source") -> ["source"]
        selection and node["op"] == "apply_poison" -> ["scarce_allocation"]
        true -> []
      end

    keys!(node, ["op", "target", "amount"] ++ extra)

    if selection and node["op"] == "apply_poison" and
         node["scarce_allocation"] != "random_target_order",
       do: raise(ArgumentError, "invalid scarce Poison allocation")

    if node["op"] == "reroll_enemy_die" and
         (node["scope"] != "enemy_intents" or node["retriggers_lock"] != false),
       do: raise(ArgumentError, "invalid enemy die reroll policy")

    op = enum!(node["op"], @effects)

    target = if(selection, do: enemy_selection!(node["target"]), else: target!(node["target"]))
    amount = quantity!(node["amount"])

    if "source" in extra,
      do: Effect.damage_from(target!(node["source"]), target, amount),
      else: apply(Effect, op, [target, amount])
  rescue
    FunctionClauseError -> raise ArgumentError, "invalid effect target or amount"
  end

  defp quantity!(%{"op" => "literal"} = node) do
    keys!(node, ["op", "unit", "value"])
    Quantity.literal(enum!(node["unit"], @units), node["value"])
  end

  defp quantity!(%{"op" => "conditional"} = node) do
    keys!(node, ["op", "unit", "condition", "yes", "no"])

    Quantity.conditional(
      condition!(node["condition"]),
      quantity!(node["yes"]),
      quantity!(node["no"])
    )
    |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "event_amount"} = node) do
    keys!(node, ["op", "unit"])
    Quantity.event_amount(enum!(node["unit"], @units))
  end

  defp quantity!(%{"op" => "saved"} = node) do
    keys!(node, ["op", "unit"])
    Quantity.saved(enum!(node["unit"], @units))
  end

  defp quantity!(%{"op" => "selection_count"} = node) do
    keys!(node, ["op", "unit"])
    Quantity.selection_count() |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "power"} = node) do
    keys!(node, ["op", "unit", "resource"])
    Quantity.power(enum!(node["resource"], [:stacks])) |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "intended_hits"} = node) do
    keys!(node, ["op", "unit", "actor"])
    Quantity.intended_hits(target!(node["actor"])) |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "living_summons"} = node) do
    keys!(node, ["op", "actor", "unit"])
    Quantity.living_summons(target!(node["actor"])) |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "shared"} = node) do
    keys!(node, ["op", "unit", "resource"])

    quantity =
      Quantity.shared(
        enum!(node["resource"], [
          :die_face,
          :living_enemy_count,
          :attacking_enemy_count,
          :player_count,
          :max_player_powers
        ])
      )

    unit!(quantity, node["unit"])
  end

  defp quantity!(%{"op" => "played_card"} = node) do
    keys!(node, ["op", "unit", "resource"])

    quantity =
      Quantity.played_card(
        enum!(node["resource"], [:retained_last_turn, :x_energy, :manual_play])
      )

    unit!(quantity, node["unit"])
  end

  defp quantity!(%{"op" => "card_count"} = node) do
    keys!(node, ["op", "unit", "owner", "zone", "filter"])
    unless node["unit"] == "count", do: raise(ArgumentError, "card count unit must be count")

    Quantity.card_count(
      target!(node["owner"]),
      enum!(node["zone"], [:hand, :discard, :exhaust, :playing, :powers, :scry]),
      card_filter!(node["filter"])
    )
  end

  defp quantity!(%{"op" => "resource"} = node) do
    keys!(node, ["op", "unit", "actor", "resource"])
    quantity = Quantity.resource(target!(node["actor"]), enum!(node["resource"], @resources))
    unit!(quantity, node["unit"])
  end

  defp quantity!(%{"op" => "card_bonus"} = node) do
    node = Map.put_new(node, "fixed_zero", false)
    keys!(node, ["op", "unit", "owner", "traits", "fixed_zero"])
    traits = node["traits"]
    fields = [:kind, :tags] ++ Spire.CardFilter.flags()
    keys!(traits, Enum.map(fields, &Atom.to_string/1))

    traits =
      Map.new(fields, fn
        :kind -> {:kind, enum!(traits["kind"], Spire.CardFilter.kinds())}
        :tags -> {:tags, Enum.map(traits["tags"], &enum!(&1, Spire.CardFilter.tags()))}
        flag -> {flag, traits[Atom.to_string(flag)]}
      end)

    Quantity.card_bonus(
      target!(node["owner"]),
      traits,
      enum!(node["unit"], [:damage, :block]),
      node["fixed_zero"]
    )
  end

  defp quantity!(%{"op" => "turn_stat"} = node) do
    keys!(node, ["op", "unit", "actor", "field"])

    Quantity.turn_stat(target!(node["actor"]), enum!(node["field"], TurnStats.fields()))
    |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "combat_stat"} = node) do
    keys!(node, ["op", "unit", "actor", "field"])

    Quantity.combat_stat(target!(node["actor"]), enum!(node["field"], CombatStats.fields()))
    |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "as"} = node) do
    keys!(node, ["op", "unit", "input"])
    Quantity.as(enum!(node["unit"], @units), quantity!(node["input"]))
  end

  defp quantity!(%{"op" => "add"} = node) do
    keys!(node, ["op", "unit", "left", "right"])
    quantity = Quantity.add(quantity!(node["left"]), quantity!(node["right"]))
    unit!(quantity, node["unit"])
  end

  defp quantity!(%{"op" => "subtract"} = node) do
    keys!(node, ["op", "unit", "floor", "left", "right"])
    unless node["floor"] == 0, do: raise(ArgumentError, "subtraction requires zero floor")
    Quantity.subtract(quantity!(node["left"]), quantity!(node["right"])) |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "multiply"} = node) do
    keys!(node, ["op", "unit", "input", "count"])
    Quantity.multiply(quantity!(node["input"]), quantity!(node["count"])) |> unit!(node["unit"])
  end

  defp quantity!(%{"op" => "scale"} = node) do
    keys!(node, ["op", "unit", "input", "factor"])
    quantity = Quantity.scale(quantity!(node["input"]), node["factor"])
    unit!(quantity, node["unit"])
  end

  defp unit!(quantity, unit) do
    unless Atom.to_string(quantity.unit) == unit,
      do: raise(ArgumentError, "inconsistent quantity unit")

    quantity
  end

  defp orb_modifier!(node) do
    keys!(node, ["orb", "timing", "op", "amount"])
    orb = enum!(node["orb"], [:all | Orbs.types()])

    case {node["op"], node["timing"], node["amount"]} do
      {"chosen_row", "both", :null} ->
        OrbModifier.chosen_row(orb)

      {"bonus", timing, amount} ->
        OrbModifier.bonus(orb, enum!(timing, [:passive, :evoke]), quantity!(amount))

      _ ->
        raise ArgumentError, "invalid Orb modifier"
    end
  end

  defp power!(node) do
    node =
      node
      |> Map.put_new("orb_modifiers", [])
      |> Map.put_new("trigger_resolution", "scaled")
      |> Map.put_new("skip_end_turn_discard", false)
      |> Map.put_new("lethal_revival", :null)
      |> Map.put_new("incoming_hit_cap", :null)
      |> Map.put_new("incoming_hit_bonus", :null)
      |> Map.put_new("block_after_damage", :null)
      |> Map.put_new("hp_floor", :null)
      |> Map.put_new("expiry", :null)
      |> Map.put_new("death_arrival", [])
      |> Map.put_new("enemy_recovery", :null)
      |> Map.put_new("regrowth", :null)
      |> Map.put_new("escape_gold_cost", :null)
      |> Map.put_new("attack_retaliation", :null)
      |> Map.put_new("facing_role", :null)
      |> Map.put_new("outgoing_damage_cap", :null)
      |> Map.put_new("turn_bonuses", [])
      |> Map.put_new("blocked_gains", [])

    keys!(node, [
      "key",
      "triggers",
      "max_stacks",
      "hit_bonuses",
      "orb_modifiers",
      "card_block_bonus",
      "card_bonuses",
      "active",
      "hp_loss_cap",
      "hp_floor",
      "incoming_hit_cap",
      "outgoing_damage_cap",
      "incoming_hit_bonus",
      "block_after_damage",
      "reset_retention",
      "turn_bonuses",
      "blocked_gains",
      "skip_end_turn_discard",
      "lethal_revival",
      "card_rules",
      "stacking",
      "trigger_resolution",
      "duration",
      "expiry",
      "death_arrival",
      "enemy_recovery",
      "regrowth",
      "escape_gold_cost",
      "attack_retaliation",
      "facing_role",
      "restriction"
    ])

    limit =
      case node["max_stacks"] do
        :null ->
          nil

        value ->
          case quantity!(value) do
            %Quantity{unit: :count, expression: {:literal, limit}} when limit > 0 -> limit
            _ -> raise ArgumentError, "Power maximum stacks must be a positive literal count"
          end
      end

    Power.new(node["key"], Enum.map(node["triggers"], &trigger!/1),
      max_stacks: limit,
      hit_bonuses: Enum.map(node["hit_bonuses"], &hit_bonus!/1),
      orb_modifiers: Enum.map(node["orb_modifiers"], &orb_modifier!/1),
      card_block_bonus:
        if(node["card_block_bonus"] == :null, do: nil, else: quantity!(node["card_block_bonus"])),
      card_bonuses:
        Enum.map(node["card_bonuses"], fn bonus ->
          bonus = Map.put_new(bonus, "cost_requirement", "any")
          keys!(bonus, ["filter", "amount", "cost_requirement"])

          Spire.CardBonus.new(card_filter!(bonus["filter"]), quantity!(bonus["amount"]),
            cost_requirement: enum!(bonus["cost_requirement"], [:any, :fixed_zero])
          )
        end),
      active: if(node["active"] == :null, do: nil, else: trigger!(node["active"])),
      hp_loss_cap:
        if(node["hp_loss_cap"] == :null, do: nil, else: hp_loss_cap!(node["hp_loss_cap"])),
      hp_floor: if(node["hp_floor"] == :null, do: nil, else: quantity!(node["hp_floor"])),
      incoming_hit_cap:
        if(node["incoming_hit_cap"] == :null, do: nil, else: quantity!(node["incoming_hit_cap"])),
      outgoing_damage_cap:
        if(node["outgoing_damage_cap"] == :null,
          do: nil,
          else: quantity!(node["outgoing_damage_cap"])
        ),
      incoming_hit_bonus:
        if(node["incoming_hit_bonus"] == :null,
          do: nil,
          else: quantity!(node["incoming_hit_bonus"])
        ),
      block_after_damage:
        if(node["block_after_damage"] == :null,
          do: nil,
          else: quantity!(node["block_after_damage"])
        ),
      reset_retention: Enum.map(node["reset_retention"], &reset_retention!/1),
      turn_bonuses: Enum.map(node["turn_bonuses"], &quantity!/1),
      blocked_gains: Enum.map(node["blocked_gains"], &enum!(&1, [:gold, :potions, :weak])),
      skip_end_turn_discard: node["skip_end_turn_discard"],
      lethal_revival: if(node["lethal_revival"] != :null, do: quantity!(node["lethal_revival"])),
      card_rules: Enum.map(node["card_rules"], &card_play_rule!/1),
      stacking: enum!(node["stacking"], [:add, :replace]),
      trigger_resolution: enum!(node["trigger_resolution"], [:scaled, :per_stack]),
      duration:
        enum!(node["duration"], [
          :combat,
          :end_turn,
          :next_turn,
          :after_reset,
          :attack_end,
          :enemy_action
        ]),
      expiry: if(node["expiry"] == :null, do: nil, else: rule!(node["expiry"])),
      death_arrival: Enum.map(node["death_arrival"], &rule!/1),
      enemy_recovery: enemy_recovery!(node["enemy_recovery"]),
      regrowth: regrowth!(node["regrowth"]),
      escape_gold_cost:
        if(node["escape_gold_cost"] == :null, do: nil, else: quantity!(node["escape_gold_cost"])),
      attack_retaliation: attack_retaliation!(node["attack_retaliation"]),
      facing_role:
        if(node["facing_role"] != :null,
          do: enum!(node["facing_role"], [:distinct_enemy_rows, :choose_player_row])
        ),
      restriction: restriction!(node["restriction"])
    )
  end

  defp attack_retaliation!(:null), do: nil

  defp attack_retaliation!(node) do
    keys!(node, ["damage", "timing", "scope", "requires_ongoing_combat"])

    unless node["timing"] == "attack_played" and node["scope"] == "targeted_once" and
             node["requires_ongoing_combat"] == true,
           do: raise(ArgumentError, "invalid Attack retaliation policy")

    Spire.AttackRetaliation.new(quantity!(node["damage"]))
  end

  defp regrowth!(:null), do: nil

  defp regrowth!(node) do
    keys!(node, ["group", "hp", "condition", "timing"])

    unless node["condition"] == "living_same_group" and node["timing"] == "round_start",
      do: raise(ArgumentError, "invalid regrowth condition")

    Spire.EnemyRegrowth.new(node["group"], quantity!(node["hp"]))
  end

  defp enemy_recovery!(:null), do: nil

  defp enemy_recovery!(node) do
    keys!(node, ["heal", "next_index", "strength", "clear"])

    Spire.EnemyRecovery.new(quantity!(node["heal"]),
      next_index: nullable(node["next_index"]),
      strength: if(node["strength"] == :null, do: nil, else: quantity!(node["strength"])),
      clear: Enum.map(node["clear"], &enum!(&1, [:weak, :vulnerable]))
    )
  end

  defp reset_retention!(node) do
    keys!(node, ["at", "resource", "amount"])
    resource = enum!(node["resource"], [:block, :energy])
    amount = quantity!(node["amount"])

    unless node["at"] == "turn_reset" and amount.unit == resource,
      do: raise(ArgumentError, "invalid turn-reset retention quantity")

    if amount == Quantity.resource(Target.relative(:self), resource), do: resource, else: amount
  end

  defp hp_loss_cap!(node) do
    keys!(node, ["op", "limit", "scope", "accounts_for", "reapplication", "protects"])
    cap = Spire.HpLossCap.new(quantity!(node["limit"]))

    expected =
      cap |> Spire.HpLossCap.mechanics() |> canonical() |> IO.iodata_to_binary() |> :json.decode()

    unless node == expected or node == %{expected | "reapplication" => "preserve_remaining"},
      do: raise(ArgumentError, "invalid HP-loss cap rules")

    cap
  end

  defp card_play_rule!(node) do
    keys!(node, ["filter", "cost", "destination", "consume", "consume_at", "copies"])

    unless node["consume_at"] == "card_start",
      do: raise(ArgumentError, "invalid card-rule timing")

    consume =
      case node["consume"] do
        "all" -> :all
        quantity -> card_rule_count!(quantity)
      end

    cost =
      case node["cost"] do
        %{} = quantity -> quantity!(quantity)
        mode -> enum!(mode, [:free, :unchanged])
      end

    CardPlayRule.new(card_filter!(node["filter"]),
      cost: cost,
      destination: enum!(node["destination"], [:exhaust, :unchanged]),
      consume: consume,
      copies: card_rule_count!(node["copies"])
    )
  end

  defp card_rule_count!(node) do
    case quantity!(node) do
      %Quantity{unit: :count, expression: {:literal, count}} -> count
      _ -> raise ArgumentError, "card-rule count must be a literal count"
    end
  end

  defp restriction!(:null), do: nil

  defp restriction!(%{"op" => "block_card_play"} = node) do
    keys!(node, ["op"])
    PowerRestriction.block_card_play()
  end

  defp restriction!(%{"op" => "card_play_budget"} = node) do
    keys!(node, ["op", "resource", "spend", "minimum_to_play", "consume_at", "exempt_tags"])

    unless node["resource"] == "card_plays_remaining" and node["consume_at"] == "card_start",
      do: raise(ArgumentError, "invalid card-play budget rules")

    literal = fn value ->
      case quantity!(value) do
        %Quantity{unit: :count, expression: {:literal, n}} -> n
        _ -> raise ArgumentError, "budget parameters must be literal counts"
      end
    end

    PowerRestriction.card_play_budget(
      spend: literal.(node["spend"]),
      minimum_to_play: literal.(node["minimum_to_play"]),
      exempt_tags:
        Enum.map(
          node["exempt_tags"],
          &enum!(&1, Spire.CardFilter.tags())
        )
    )
  end

  defp restriction!(_), do: raise(ArgumentError, "invalid Power restriction")

  defp hit_bonus!(node) do
    node = Map.put_new(node, "binding", "owner")
    keys!(node, ["op", "applies_to", "condition", "amount", "binding"])
    _ = enum!(node["op"], [:hit_bonus])

    HitBonus.new(condition!(node["condition"]), quantity!(node["amount"]),
      applies_to: enum!(node["applies_to"], [:all_hits, :shiv_token]),
      binding: enum!(node["binding"], [:owner, :target])
    )
  end

  defp condition!(%{"op" => "history_match"} = node) do
    keys!(node, ["op", "owner", "cost", "current_card", "scope", "cost_rules"])

    unless node["scope"] == "any_player_this_turn" and
             node["cost_rules"] == "copying_player_current_cost",
           do: raise(ArgumentError, "invalid history match policy")

    Condition.history_match(
      target!(node["owner"]),
      quantity!(node["cost"]),
      if(node["current_card"] == :null, do: nil, else: card_ref!(node["current_card"]))
    )
  end

  defp condition!(%{"op" => "stance_is"} = node) do
    keys!(node, ["op", "owner", "stance"])
    Condition.stance_is(target!(node["owner"]), enum!(node["stance"], Stance.values()))
  end

  defp condition!(%{"op" => "die_rolled"} = node) do
    keys!(node, ["op", "arguments"])
    unless node["arguments"] == [], do: raise(ArgumentError, "die guard takes no arguments")
    Condition.die_rolled()
  end

  defp condition!(%{"op" => "card_retention_granted"} = node) do
    keys!(node, ["op", "owner", "card"])
    Condition.card_retention_granted(target!(node["owner"]), card_ref!(node["card"]))
  end

  defp condition!(%{"op" => "defeated_ally"} = node) do
    keys!(node, ["op", "selection"])
    Condition.defeated_ally(enemy_selection!(node["selection"]))
  end

  defp condition!(%{"op" => "card_in"} = node) do
    keys!(node, ["op", "owner", "card", "zone"])

    Condition.card_in(
      target!(node["owner"]),
      card_ref!(node["card"]),
      enum!(node["zone"], [:hand, :discard, :exhaust, :playing, :powers, :scry])
    )
  end

  defp condition!(node) do
    keys!(node, ["op", "arguments"])

    case enum!(node["op"], @comparisons ++ [:all, :any, :not]) do
      :all ->
        Condition.all(Enum.map(node["arguments"], &condition!/1))

      :any ->
        Condition.any(Enum.map(node["arguments"], &condition!/1))

      :not ->
        [condition] = node["arguments"]
        Condition.negate(condition!(condition))

      comparison ->
        [left, right] = node["arguments"]
        Condition.compare(comparison, quantity!(left), quantity!(right))
    end
  end

  defp enum!(value, allowed) do
    Enum.find(allowed, &(Atom.to_string(&1) == value)) ||
      raise ArgumentError, "unknown enum value"
  end

  defp trigger!(node) do
    keys!(node, [
      "event",
      "actor",
      "actor_role",
      "card",
      "card_filter",
      "body",
      "condition",
      "resolution_condition",
      "max_per_turn",
      "max_per_combat"
    ])

    Trigger.new(enum!(node["event"], Event.types()), rule!(node["body"]),
      actor: if(node["actor"] == :null, do: nil, else: target!(node["actor"])),
      actor_role:
        if(node["actor_role"] == :null,
          do: nil,
          else: enum!(node["actor_role"], [:player, :enemy])
        ),
      card: if(node["card"] == :null, do: nil, else: card_ref!(node["card"])),
      card_filter:
        if(node["card_filter"] == :null, do: nil, else: card_filter!(node["card_filter"])),
      condition: condition!(node["condition"]),
      resolution_condition: condition!(node["resolution_condition"]),
      max_per_turn: nullable(node["max_per_turn"]),
      max_per_combat: nullable(node["max_per_combat"])
    )
  end

  # Worker exchange preserves identity recursively; mechanics deliberately excludes it.
  defp worker_data(%Program{op: :sequence, arguments: rules}),
    do: %{op: :sequence, effects: Enum.map(rules, &worker_data/1)}

  defp worker_data(%Program{op: :conditional, arguments: [condition, yes, no]}),
    do: %{
      op: :conditional,
      condition: worker_data(condition),
      yes: worker_data(yes),
      no: worker_data(no)
    }

  defp worker_data(%Program{op: :each_enemy, arguments: [_selection, body]} = rule),
    do: Map.put(Program.mechanics(rule), :body, worker_data(body))

  defp worker_data(%Program{op: op, arguments: [quantity, body]} = rule)
       when op in [:snapshot, :repeat],
       do:
         rule
         |> Program.mechanics()
         |> Map.put(:body, worker_data(body))
         |> Map.put(if(op == :snapshot, do: :quantity, else: :count), worker_data(quantity))

  defp worker_data(%Program{} = rule), do: Program.mechanics(rule)

  defp worker_data(%Spire.EnemyRegrowth{} = rule) do
    Map.put(Spire.EnemyRegrowth.mechanics(rule), :group, rule.group)
  end

  defp worker_data(%Spire.Summon{} = rule) do
    Map.merge(Spire.Summon.mechanics(rule), %{
      roster: Enum.map(rule.roster, &enemy_definition_data/1),
      group: rule.group,
      pool: rule.pool,
      on_arrival: if(rule.on_arrival, do: worker_data(rule.on_arrival))
    })
  end

  defp worker_data(%RunItemHandoff{suspended_frames: 0} = rule),
    do: RunItemHandoff.mechanics(rule)

  defp worker_data(%RunItemHandoff{} = rule),
    do: Map.put(RunItemHandoff.mechanics(rule), :suspended_frames, rule.suspended_frames)

  defp worker_data(%module{} = value) do
    node = module.mechanics(value)

    node = worker_fields(Map.from_struct(value), node)

    if module in [Card, Power, Potion], do: Map.put(node, :key, value.key), else: node
  end

  defp worker_data(values) when is_list(values), do: Enum.map(values, &worker_data/1)
  defp worker_data(value), do: value

  # Use an explicit worker_data clause when mechanics renames or restructures a field
  # that contains definitions. For matching fields, descend through maps and sequences.
  defp worker_fields(source, projected) do
    Map.new(projected, fn {key, child} ->
      {key, worker_child(Map.get(source, key), child)}
    end)
  end

  defp worker_child(%module{} = child, projected) when is_map(projected) do
    if function_exported?(module, :mechanics, 1) and module.mechanics(child) == projected,
      do: worker_data(child),
      else: projected
  end

  defp worker_child(source, projected) when is_map(source) and is_map(projected),
    do: worker_fields(source, projected)

  defp worker_child(source, projected)
       when is_list(source) and is_list(projected) and length(source) == length(projected),
       do: Enum.zip_with(source, projected, &worker_child/2)

  defp worker_child(source, projected) when is_tuple(source) and is_tuple(projected) do
    source |> Tuple.to_list() |> worker_child(Tuple.to_list(projected)) |> List.to_tuple()
  end

  defp worker_child(_source, projected), do: projected

  defp card_data(card), do: worker_data(card)

  defp enemy_definition_data(definition),
    do: %{
      key: definition.key,
      hp: definition.hp,
      pattern: worker_data(definition.pattern),
      traits: definition.traits
    }

  defp enemy_definition!(node) do
    node = Map.put_new(node, "traits", [])
    keys!(node, ["key", "hp", "pattern", "traits"])
    traits = Enum.map(node["traits"], &enum!(&1, Actor.enemy_traits()))

    Spire.EnemyDefinition.new(node["key"], node["hp"], enemy_pattern!(node["pattern"]),
      traits: traits
    )
  end

  defp reaction_data(reactions) do
    Reactions.observe(reactions)
    |> Map.put(
      :triggers,
      Map.new(reactions.triggers, fn {id, trigger} -> {id, worker_data(trigger)} end)
    )
    |> Map.put(
      :pending,
      Enum.map(reactions.pending, fn pending ->
        %{pending | body: worker_data(pending.body), condition: worker_data(pending.condition)}
      end)
    )
  end

  defp choice_data(nil), do: nil

  defp choice_data(choice) do
    Choices.observe(choice)
    |> Map.put(:spec, worker_data(choice.spec))
    |> Map.put(:continuation, Enum.map(choice.continuation, &worker_data/1))
    |> Map.put(
      :catalog,
      if(choice.catalog, do: :json.decode(encode_catalog(choice.catalog)), else: nil)
    )
    |> Map.put(
      :completion,
      if(choice.completion, do: Map.update!(choice.completion, :card, &card_data/1), else: nil)
    )
  end

  defp choice!(:null), do: nil

  defp choice!(node) do
    keys!(node, [
      "spec",
      "minimum",
      "maximum",
      "candidates",
      "continuation",
      "completion",
      "ethereal",
      "catalog"
    ])

    spec = rule!(node["spec"])

    unless is_struct(spec, ChooseCards) or is_struct(spec, ChooseEnemy) or
             is_struct(spec, ChoosePlayer) or
             is_struct(spec, ChooseOption) or is_struct(spec, Scry) or
             match?(%Shivs{op: :shiv_overflow}, spec),
           do: raise(ArgumentError, "invalid choice spec")

    candidates = node["candidates"]
    minimum = nonnegative!(node["minimum"])
    maximum = nonnegative!(node["maximum"])

    unless is_list(candidates) and
             Enum.all?(candidates, fn value ->
               if is_struct(spec, ChooseOption),
                 do: is_integer(value) and value >= 0,
                 else: is_binary(value)
             end) and
             length(Enum.uniq(candidates)) == length(candidates) and minimum <= maximum and
             maximum <= length(candidates) and maximum > 0 and is_boolean(node["ethereal"]),
           do: raise(ArgumentError, "invalid pending choice bounds")

    completion =
      if node["completion"] == :null,
        do: nil,
        else:
          (fn ->
             c = node["completion"]
             keys!(c, ["owner", "copy", "card"])

             unless is_binary(c["owner"]) and is_binary(c["copy"]),
               do: raise(ArgumentError, "invalid card completion")

             %{owner: c["owner"], copy: c["copy"], card: card!(c["card"])}
           end).()

    %PendingChoice{
      spec: spec,
      minimum: minimum,
      maximum: maximum,
      candidates: candidates,
      continuation: Enum.map(node["continuation"], &rule!/1),
      completion: completion,
      ethereal: node["ethereal"],
      catalog:
        if(node["catalog"] == :null,
          do: nil,
          else: node["catalog"] |> canonical() |> IO.iodata_to_binary() |> decode_catalog()
        )
    }
  end

  defp die_control!(node) do
    keys!(node, ["mode", "delta", "max_uses", "condition"])

    DieControl.new(enum!(node["mode"], [:adjust, :reroll, :select]),
      delta: node["delta"],
      max_uses: node["max_uses"],
      condition: condition!(node["condition"])
    )
  end

  defp enemy_pattern!(node) do
    keys!(node, ["script", "die_moves", "loop_start", "setup"])

    EnemyPattern.new(
      script: Enum.map(node["script"], &enemy_move!/1),
      die_moves: Enum.map(node["die_moves"], &enemy_move!/1),
      loop_start: nullable(node["loop_start"]),
      setup: rule!(node["setup"])
    )
  end

  defp enemy_move!(node) do
    node = node |> Map.put_new("facing", :null) |> Map.put_new("sleep_until", :null)

    keys!(node, [
      "body",
      "intent",
      "faces",
      "next_index",
      "branches",
      "acts_last",
      "facing",
      "sleep_until"
    ])

    branches =
      Enum.map(node["branches"], fn branch ->
        keys!(branch, ["condition", "next_index"])
        {condition!(branch["condition"]), branch["next_index"]}
      end)

    EnemyMove.new(rule!(node["body"]),
      intent: rule!(node["intent"]),
      facing: if(node["facing"] != :null, do: rule!(node["facing"])),
      sleep_until: if(node["sleep_until"] != :null, do: condition!(node["sleep_until"])),
      faces: node["faces"],
      next_index: nullable(node["next_index"]),
      branches: branches,
      acts_last: node["acts_last"]
    )
  end

  defp enemy_track!(node, pattern) do
    keys!(node, ["turns_taken", "forced_index", "selection"])

    selection =
      if node["selection"] == :null do
        nil
      else
        keys!(node["selection"], ["kind", "index"])

        %{
          kind: enum!(node["selection"]["kind"], [:script, :die]),
          index: node["selection"]["index"]
        }
      end

    EnemyPattern.validate_track!(pattern, %EnemyTrack{
      turns_taken: node["turns_taken"],
      forced_index: nullable(node["forced_index"]),
      selection: selection
    })
  end

  defp card_cost!(%{"op" => "x_cost"} = node) do
    keys!(node, ["op", "unit", "minimum", "maximum", "free_play_x", "discard_order", "waived"])

    cost =
      case quantity!(node["minimum"]) do
        %Quantity{unit: :energy, expression: {:literal, n}} -> CardCost.x(n)
        _ -> raise ArgumentError, "X minimum must be literal Energy"
      end

    unless is_boolean(node["waived"]) and
             (not node["waived"] or cost.minimum == Quantity.literal(:energy, 0)),
           do: raise(ArgumentError, "invalid waived X cost")

    cost = %{cost | waived: node["waived"]}

    expected =
      cost |> CardCost.mechanics() |> canonical() |> IO.iodata_to_binary() |> :json.decode()

    unless node == expected, do: raise(ArgumentError, "invalid X cost rules")
    cost
  end

  defp card_cost!(node), do: quantity!(node)

  defp card!(node) do
    keys!(node, [
      "key",
      "cost",
      "printed_cost",
      "kind",
      "body",
      "target",
      "destination",
      "playable",
      "copyable",
      "replayable",
      "copyable_by_history",
      "play_condition",
      "retain",
      "ethereal",
      "exhaust_destination",
      "unplayable_destination",
      "intrinsic",
      "on_scry_discard",
      "on_draw",
      "upgrade",
      "rarity",
      "character",
      "tags",
      "contains_strike",
      "recoverable_from_exhaust",
      "purgeable",
      "on_master_deck_remove"
    ])

    Card.new(
      node["key"],
      card_cost!(node["cost"]),
      enum!(node["kind"], [:attack, :skill, :power, :status, :curse]),
      rule!(node["body"]),
      printed_cost:
        if(node["printed_cost"] == :null, do: nil, else: card_cost!(node["printed_cost"])),
      target: enum!(node["target"], [:none, :enemy]),
      destination: enum!(node["destination"], [:discard, :exhaust, :powers, :draw]),
      playable: node["playable"],
      copyable: node["copyable"],
      replayable: node["replayable"],
      copyable_by_history: node["copyable_by_history"],
      play_condition: condition!(node["play_condition"]),
      retain: node["retain"],
      ethereal: node["ethereal"],
      exhaust_destination: enum!(node["exhaust_destination"], [:exhaust, :supply]),
      unplayable_destination: enum!(node["unplayable_destination"], [:discard, :exhaust]),
      intrinsic: Enum.map(node["intrinsic"], &trigger!/1),
      on_scry_discard:
        if(node["on_scry_discard"] == :null, do: nil, else: rule!(node["on_scry_discard"])),
      on_draw: if(node["on_draw"] == :null, do: nil, else: rule!(node["on_draw"])),
      upgrade: if(node["upgrade"] == :null, do: nil, else: card!(node["upgrade"])),
      rarity:
        if(node["rarity"] == :null,
          do: nil,
          else: enum!(node["rarity"], [:basic, :common, :uncommon, :rare, :special, :curse])
        ),
      character:
        if(node["character"] == :null,
          do: nil,
          else: enum!(node["character"], [:ironclad, :silent, :defect, :watcher])
        ),
      tags:
        Enum.map(
          node["tags"],
          &enum!(&1, Spire.CardFilter.tags())
        ),
      contains_strike: node["contains_strike"],
      recoverable_from_exhaust: node["recoverable_from_exhaust"],
      purgeable: node["purgeable"],
      on_master_deck_remove:
        if(node["on_master_deck_remove"] == :null,
          do: nil,
          else: rule!(node["on_master_deck_remove"])
        )
    )
  end

  defp reactions!(node) do
    keys!(node, [
      "triggers",
      "pending",
      "turn_uses",
      "combat_uses",
      "next_id",
      "next_batch",
      "one_shots",
      "next_schedule"
    ])

    triggers = Map.new(node["triggers"], fn {id, trigger} -> {id, trigger!(trigger)} end)

    pending =
      Enum.map(node["pending"], fn entry ->
        keys!(entry, ["id", "batch", "trigger", "body", "condition"])

        unless is_binary(entry["trigger"]),
          do: raise(ArgumentError, "invalid trigger instance ID")

        %{
          id: nonnegative!(entry["id"]),
          batch: nonnegative!(entry["batch"]),
          trigger: entry["trigger"],
          body: rule!(entry["body"]),
          condition: condition!(entry["condition"])
        }
      end)

    next_id = nonnegative!(node["next_id"])
    next_batch = nonnegative!(node["next_batch"])
    next_schedule = nonnegative!(node["next_schedule"])
    one_shots = node["one_shots"]

    unless is_list(one_shots) and one_shots == Enum.sort(Enum.uniq(one_shots)) and
             Enum.all?(one_shots, fn id ->
               is_binary(id) and Map.has_key?(triggers, id) and
                 String.starts_with?(id, "@scheduled/") and
                 case Integer.parse(String.replace_prefix(id, "@scheduled/", "")) do
                   {number, ""} ->
                     number >= 0 and number < next_schedule and
                       id == "@scheduled/" <> Integer.to_string(number)

                   _ ->
                     false
                 end
             end),
           do: raise(ArgumentError, "inconsistent one-shot ability registry")

    ids = Enum.map(pending, & &1.id)
    batches = Enum.map(pending, & &1.batch)

    unless length(ids) == length(Enum.uniq(ids)) and ids == Enum.sort(ids) and
             batches == Enum.sort(batches) and
             Enum.all?(pending, &(&1.id < next_id and &1.batch < next_batch)),
           do: raise(ArgumentError, "inconsistent reaction queue")

    %ReactionState{
      triggers: triggers,
      pending: pending,
      next_id: next_id,
      next_batch: next_batch,
      one_shots: one_shots,
      next_schedule: next_schedule,
      turn_uses: usage!(node["turn_uses"]),
      combat_uses: usage!(node["combat_uses"])
    }
  end

  defp usage!(map) when is_map(map),
    do: Map.new(map, fn {id, count} -> {id, nonnegative!(count)} end)

  defp nonnegative!(value) when is_integer(value) and value >= 0, do: value
  defp nonnegative!(_value), do: raise(ArgumentError, "expected a nonnegative integer")
  defp nullable(:null), do: nil
  defp nullable(value), do: value

  defp card_filter!(%{"op" => "flag"} = node) do
    keys!(node, ["op", "flag", "value"])
    CardFilter.flag(enum!(node["flag"], CardFilter.flags()), node["value"])
  end

  defp card_filter!(%{"op" => "kind"} = node) do
    keys!(node, ["op", "kind"])
    CardFilter.kind(enum!(node["kind"], CardFilter.kinds()))
  end

  defp card_filter!(%{"op" => "rarity"} = node) do
    keys!(node, ["op", "rarity"])
    CardFilter.rarity(enum!(node["rarity"], CardFilter.rarities()))
  end

  defp card_filter!(%{"op" => "tag"} = node) do
    keys!(node, ["op", "tag"])
    CardFilter.tag(enum!(node["tag"], CardFilter.tags()))
  end

  defp card_filter!(node) do
    keys!(node, ["op", "arguments"])
    arguments = Enum.map(node["arguments"], &card_filter!/1)

    case enum!(node["op"], [:all, :any, :not]) do
      :all ->
        CardFilter.all(arguments)

      :any ->
        CardFilter.any(arguments)

      :not ->
        [arg] = arguments
        CardFilter.negate(arg)
    end
  end

  defp card_ref!(id) when is_binary(id), do: id

  defp card_ref!(%{"binding" => name} = reference) do
    keys!(reference, ["binding"])
    CardRef.relative(enum!(name, [:source, :chosen, :drawn]))
  end

  defp enemy_selection!(%{"scope" => "all_enemies"} = node) do
    keys!(node, ["scope"])
    EnemySelection.all()
  end

  defp enemy_selection!(%{"scope" => "enemy_row"} = node) do
    keys!(node, ["scope", "anchor"])
    EnemySelection.row(target!(node["anchor"]))
  end

  defp enemy_selection!(%{"scope" => "other_enemies"} = node) do
    keys!(node, ["scope", "anchor"])
    EnemySelection.other(target!(node["anchor"]))
  end

  defp enemy_selection!(%{"scope" => "other_attacking_enemies"} = node) do
    keys!(node, ["scope", "anchor"])
    EnemySelection.other_attacking(target!(node["anchor"]))
  end

  defp enemy_selection!(%{"scope" => "summoner"} = node) do
    keys!(node, ["scope", "anchor"])
    EnemySelection.summoner(target!(node["anchor"]))
  end

  defp enemy_selection!(%{"scope" => "ally_in_row"} = node) do
    keys!(node, ["scope", "anchor", "trait"])

    EnemySelection.ally_in_row(
      target!(node["anchor"]),
      enum!(node["trait"], Actor.enemy_traits())
    )
  end

  defp enemy_selection!(_), do: raise(ArgumentError, "invalid enemy set selector")

  defp hit_targets!(targets) when is_list(targets), do: Enum.map(targets, &target!/1)
  defp hit_targets!(targets), do: enemy_selection!(targets)

  defp target!(id) when is_binary(id), do: id

  defp target!(%{"event_binding" => name} = reference) do
    keys!(reference, ["event_binding"])
    Target.event(enum!(name, [:actor, :target]))
  end

  defp target!(%{"binding" => name} = reference) do
    keys!(reference, ["binding"])

    Target.relative(
      enum!(name, [
        :self,
        :target,
        :chosen_enemy,
        :chosen_player,
        :all_players,
        :row_player,
        :source_player
      ])
    )
  end

  defp keys!(map, keys) when is_map(map) do
    unless Enum.sort(Map.keys(map)) == Enum.sort(keys),
      do: raise(ArgumentError, "missing or unexpected fields")
  end

  defp data(value) when is_map(value),
    do:
      Map.new(value, fn {key, value} ->
        {if(is_atom(key), do: Atom.to_string(key), else: key), data(value)}
      end)

  defp data(value) when is_list(value), do: Enum.map(value, &data/1)
  defp data(:null), do: nil
  defp data(value) when value in [true, false, nil], do: value
  defp data(value) when is_atom(value), do: Atom.to_string(value)
  defp data(value), do: value

  defp canonical(map) when is_map(map) do
    pairs =
      map
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(fn {key, value} ->
        [:json.encode(key), ?:, canonical(value)]
      end)

    [?{, Enum.intersperse(pairs, ?,), ?}]
  end

  defp canonical(list) when is_list(list),
    do: [?[, Enum.intersperse(Enum.map(list, &canonical/1), ?,), ?]]

  defp canonical(nil), do: "null"
  defp canonical(value), do: :json.encode(value)
end
