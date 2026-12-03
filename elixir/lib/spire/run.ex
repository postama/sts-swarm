defmodule Spire.Run do
  @moduledoc """
  Solo run scheduler. The struct is private simulation data. Use observe/1 for
  player-visible state and step/2 for checked transitions.
  """

  alias Spire.{
    CardSupply,
    Combat,
    PotionInventory,
    RNG,
    RunEncounterDeck,
    RunItems,
    RunMap,
    State
  }

  alias Spire.Content.BoardGame.{Cards, Encounters, Events, Relics}
  alias Spire.{Catalog, Daily, Effect, Merchant, Neow, Quantity, RunDecks, RunEvent, RunRewards}

  @regions [:exordium, :city, :beyond, :ending]
  @act_keys [:ruby, :sapphire, :emerald]
  @starter_relics %{
    ironclad: "BoardGame:BurningBlood",
    silent: "BGRing of the Snake",
    defect: "BGCrackedCore",
    watcher: "BoardGame:BGMiracles"
  }

  @enforce_keys [:items, :maps, :rng]
  defstruct [
    :items,
    :maps,
    :rng,
    :position,
    :combat,
    :active_encounter,
    :shop,
    :event,
    :event_encounter,
    :opening,
    :quick_start,
    :draft,
    :character,
    neow_complete: false,
    daily: [],
    daily_transform: false,
    daily_event: false,
    daily_outcomes: %{specialized_card: nil, sealed_rarities: nil},
    specialized: [],
    floor: 0,
    event_decks: %{},
    colorless_unlocked: false,
    region: :exordium,
    maps_revealed: [],
    phase: :entry,
    uncertain_future: false,
    ascension: 0,
    bosses_defeated: 0,
    act_keys: [],
    act_four_unlocked: false,
    rewards: %RunRewards{},
    encounter_decks: %{},
    enemy_pools: %{}
  ]

  @doc "Starts a seeded solo board-game run from a prepared starter deck and character."
  def board_game(%RunItems{} = items, maps, character, options \\ []) do
    seed = Keyword.get(options, :seed, 0)
    inventory = PotionInventory.get(items.state, items.owner)

    deal_options =
      options
      |> Keyword.put(:owned_relics, RunItems.owned_relics(items))
      |> Keyword.put(:owned_potions, inventory.items)

    {decks, potions} = RunDecks.deal(character, seed, deal_options)
    state = PotionInventory.put_deck(items.state, items.state.potion_deck || potions)
    {event_seed, _} = RNG.next53(RNG.new(seed))
    state = %{state | rng: RNG.new(Keyword.get(options, :event_seed, event_seed))}
    items = %{items | state: state, decks: Map.merge(decks, items.decks)}
    items = if character == :defect, do: set_defect_board(items), else: items

    items =
      Enum.reduce(
        [Map.fetch!(@starter_relics, character), "BoardGame:BGTheDieRelic"],
        items,
        fn key, items ->
          if Map.has_key?(items.relics, key),
            do: items,
            else: RunItems.equip(items, Relics.fetch!(key))
        end
      )

    items =
      RunItems.resolve_effects(items, [Effect.gain_gold(items.owner, Quantity.literal(:gold, 2))])

    new(
      items,
      maps,
      options |> Keyword.put(:character, character) |> Keyword.put_new(:neow, true)
    )
  end

  defp set_defect_board(items) do
    actor = State.actor!(items.state, items.owner)

    %{
      items
      | state:
          State.put_actor(items.state, items.owner, %{actor | orb_board: :defect, orb_slots: 3})
    }
  end

  def new(%RunItems{} = items, maps, options \\ []) when is_map(maps) do
    run = %__MODULE__{
      items: items,
      maps: maps,
      character: Keyword.get(options, :character),
      event_decks: Keyword.get(options, :event_decks, %{}),
      colorless_unlocked:
        Keyword.get(options, :colorless_unlocked, Map.get(items.decks, :colorless, []) != []),
      rng: RNG.new(Keyword.get(options, :seed, 0)),
      ascension: Keyword.get(options, :ascension, 0),
      uncertain_future: Keyword.get(options, :uncertain_future, false),
      encounter_decks: Keyword.get(options, :encounter_decks, %{}),
      act_four_unlocked: Keyword.get(options, :act_four_unlocked, false),
      act_keys: Enum.sort(Keyword.get(options, :act_keys, []))
    }

    unless run.ascension in 0..13 and is_boolean(run.uncertain_future) and
             is_boolean(run.act_four_unlocked) and run.act_keys -- @act_keys == [] and
             Enum.all?(maps, fn {region, map} ->
               region in @regions and is_struct(map, RunMap)
             end) and Map.has_key?(maps, :exordium) do
      raise ArgumentError, "invalid run options or maps"
    end

    maps =
      if run.act_four_unlocked,
        do: Map.put(maps, :ending, RunMap.ending(run.ascension)),
        else: Map.delete(maps, :ending)

    {decks, rng} =
      if run.character,
        do: RunDecks.add_foreign(items.decks, run.character, run.rng),
        else: {items.decks, run.rng}

    daily = Keyword.get(options, :daily)
    {modifiers, rng} = if daily, do: Daily.select(daily, rng), else: {[], rng}
    items = %{items | decks: decks}

    %{
      run
      | maps: maps,
        rng: rng,
        items: items,
        daily: modifiers,
        daily_outcomes: Daily.outcomes!(modifiers, options),
        uncertain_future: run.uncertain_future or :uncertain_future in modifiers
    }
    |> prepare_map()
    |> apply_ascension_start()
    |> deal_encounters()
    |> deal_events()
    |> start_opening(if(daily, do: :daily, else: Keyword.get(options, :neow, false)))
  end

  def observe(%__MODULE__{} = run) do
    visible_map = RunMap.observe(map(run), run.maps_revealed, run.uncertain_future)

    %{
      region: run.region,
      character: run.character,
      daily: run.daily,
      floor: run.floor,
      ascension: run.ascension,
      bosses_defeated: run.bosses_defeated,
      act_keys: run.act_keys,
      act_four_unlocked: run.act_four_unlocked,
      position: run.position,
      room: current_room(run),
      map: visible_map,
      boss: observe_boss(run, visible_map),
      phase: run.phase,
      items: RunItems.observe(run.items),
      rewards: RunRewards.observe(run.rewards, run.items),
      combat: if(run.combat, do: Combat.observe(run.combat)),
      shop: if(run.shop, do: Merchant.observe(run.shop, run.ascension, run.items)),
      event: if(run.event, do: RunEvent.observe(run.event, run.items, run.character)),
      opening: if(run.opening, do: RunEvent.observe(run.opening, run.items, run.character)),
      quick_start: run.quick_start,
      draft: Daily.observe_draft(run.draft),
      specialized: Enum.map(run.specialized, &Spire.Card.mechanics/1),
      legal_actions: legal_actions(run)
    }
  end

  defp observe_boss(%{active_encounter: {:boss, key}, ascension: level}, _visible_map),
    do: Encounters.observe_boss(key, level)

  defp observe_boss(%{phase: phase}, _visible_map)
       when phase in [:boss_defeated, :lost, :won],
       do: nil

  defp observe_boss(run, %{rooms: rooms}) do
    with false <- run.phase == :combat and current_room(run) == :boss,
         true <- Enum.any?(rooms, &(&1.kind == :boss)),
         [key | _] <- get_in(run.encounter_decks, [run.region, :boss]) do
      Encounters.observe_boss(key, run.ascension)
    else
      _ -> nil
    end
  end

  def legal_actions(%{phase: :lost}), do: []
  def legal_actions(%{phase: :won}), do: []

  def legal_actions(%{phase: :combat, combat: combat, items: items}) do
    cond do
      items.combat_item ->
        Enum.map(RunItems.combat_item_actions(items, combat), &{:combat_item, &1}) ++
          if(
            RunItems.settled?(items) and is_nil(combat.state.pending_choice) and
              combat.state.reactions.pending == [],
            do: [:resume_combat_item],
            else: []
          )

      combat.state.run_item_request ->
        [:open_combat_item]

      combat.phase in [:won, :lost] ->
        [:finish_combat | Enum.map(Combat.legal_actions(combat), &{:combat, &1})]

      true ->
        Enum.map(Combat.legal_actions(combat), &{:combat, &1})
    end
  end

  def legal_actions(%{items: items} = run) do
    item_actions = Enum.map(RunItems.legal_actions(items), &{:item, &1}) ++ manual_actions(run)

    cond do
      not RunItems.settled?(items) ->
        item_actions

      not RunRewards.empty?(run.rewards) ->
        daily_actions(run) ++
          sapphire_actions(run) ++
          RunRewards.legal_actions(run.rewards, items, run.daily, run.character) ++ item_actions

      run.daily_transform ->
        daily_actions(run) ++ item_actions

      run.shop ->
        Enum.map(Merchant.legal_actions(run.shop, items, run.ascension), &{:shop, &1}) ++
          item_actions

      true ->
        room_actions(run) ++ item_actions
    end
  end

  defp manual_actions(run) do
    locked = not is_nil(run.event) and run.event.definition.locks_relic_activation

    if RunItems.settled?(run.items) and not locked,
      do: Enum.map(RunItems.active_relics(run.items), &{:activate_relic, &1}),
      else: []
  end

  def step(%__MODULE__{} = run, action) do
    unless action in legal_actions(run), do: raise(ArgumentError, "illegal run action")

    updated =
      run |> apply_action(action) |> settle_event() |> settle_daily_event() |> settle_opening()

    if updated.phase != :combat and State.actor!(updated.items.state, updated.items.owner).hp == 0,
      do: %{updated | phase: :lost},
      else: updated
  end

  @doc "Resolved consequences for visible actions, or a boundary before concealed state is read."
  def preview(%__MODULE__{} = run, action) do
    unless action in legal_actions(run), do: raise(ArgumentError, "illegal run action")

    case action do
      {:combat, action} ->
        run.combat |> Combat.preview(action) |> Map.put(:scope, :combat)

      _ ->
        case preview_boundary(run, action) do
          nil ->
            next = step(run, action)

            %{
              scope: :run,
              observation: observe(next),
              trace: resource_changes(run.items, next.items)
            }

          boundary ->
            %{
              scope: :run,
              status: :requires_resolution,
              observation: observe(run),
              trace: [],
              blocked_effect: %{op: boundary}
            }
        end
    end
  end

  defp preview_boundary(run, {:enter_room, room}), do: room_preview_boundary(run, room)
  defp preview_boundary(run, {:ignore_path, _relic, room}), do: room_preview_boundary(run, room)

  defp preview_boundary(_run, action)
       when action in [:recall, :finish_room, :end_run, :claim_sapphire],
       do: nil

  defp preview_boundary(_run, {:smith, _copy}), do: nil
  defp preview_boundary(_run, {:discard_for_reward, _index}), do: nil
  defp preview_boundary(_run, {:claim_reward, :gold}), do: nil
  defp preview_boundary(_run, {:claim_reward, :potion, :take}), do: nil
  defp preview_boundary(_run, {:claim_reward, :upgrade, {:choose_run_cards, _}}), do: nil

  defp preview_boundary(_run, {:claim_reward, kind, {:claim_run_reward, _}})
       when kind in [:normal, :upgraded_normal, :rare],
       do: nil

  defp preview_boundary(_run, {action, _})
       when action in [:claim_bonus_potion, :skip_bonus_potion],
       do: nil

  defp preview_boundary(_run, {:claim_reward, :transform, _}), do: :random_transform

  defp preview_boundary(_run, {:claim_reward, kind, _}) when kind in [:relic, :boss],
    do: :relic_acquisition

  defp preview_boundary(_run, {:skip_reward, _kind}), do: nil
  defp preview_boundary(_run, :begin_combat), do: :encounter_setup
  defp preview_boundary(_run, :advance_region), do: :act_setup
  defp preview_boundary(_run, :daily_transform), do: :random_transform
  defp preview_boundary(_run, {:reveal_reward, _kind}), do: :reward_reveal
  defp preview_boundary(_run, {:reveal_reward, _kind, _sources}), do: :reward_reveal

  defp preview_boundary(run, {:shop, {:buy_shop_item, index}}) do
    if Enum.at(run.shop.stock, index).source == :relic, do: :relic_acquisition
  end

  defp preview_boundary(run, {:shop, {:shop_remove, copy}}) do
    card = Catalog.card!(run.items.catalog, run.items.state, copy)
    if card.on_master_deck_remove, do: :card_removal_effect
  end

  defp preview_boundary(_run, {:shop, {:discard_shop_potion, _}}), do: nil

  defp preview_boundary(run, {:shop, action}) do
    closes_visit =
      case action do
        :close_shop -> run.shop.stock == []
        :return_shop_stock -> true
        {:return_shop_item, _} -> length(run.shop.stock) == 1
      end

    if run.quick_start && closes_visit, do: :act_setup
  end

  defp preview_boundary(run, :rest) do
    if Enum.any?(RunItems.owned_relics(run.items), fn relic ->
         Enum.any?(relic.run_hooks, fn hook ->
           hook.event == :rest and
             Enum.any?(hook.effects, &(Map.get(&1, :op) not in [:heal, :remove_cards]))
         end)
       end),
       do: :rest_hook
  end

  defp preview_boundary(run, {:event, key}) do
    option =
      Enum.find(run.event.definition.options, &(&1.key == key and &1.stage == run.event.stage))

    immediate = [
      :heal,
      :heal_full,
      :lose_hp,
      :damage,
      :gain_gold,
      :lose_gold,
      :lose_all_gold,
      :upgrade_cards,
      :upgrade_first
    ]

    if run.event.skip_option == key or option.opens_shop or
         Enum.any?(option.effects, &(&1.op not in immediate)),
       do: :event_resolution
  end

  defp preview_boundary(_run, _action), do: :run_resolution

  defp room_preview_boundary(run, key) do
    visible = RunMap.observe(map(run), run.maps_revealed, run.uncertain_future)

    case Enum.find(visible.rooms, &(&1.key == key)).kind do
      nil -> :room_reveal
      :shop -> :merchant_stock
      :event -> :event_reveal
      _ -> nil
    end
  end

  defp resource_changes(before, after_items) do
    a = State.actor!(before.state, before.owner)
    b = State.actor!(after_items.state, after_items.owner)

    for {resource, unit} <- [hp: :hp, max_hp: :hp, block: :block, gold: :gold],
        Map.fetch!(a, resource) != Map.fetch!(b, resource) do
      %{
        op: :resource_change,
        resource: resource,
        before: Quantity.mechanics(Quantity.literal(unit, Map.fetch!(a, resource))),
        after: Quantity.mechanics(Quantity.literal(unit, Map.fetch!(b, resource)))
      }
    end
  end

  defp room_actions(%{phase: :opening_choice} = run) do
    for {:event, key} <- RunEvent.actions(run.opening, run.items, run.character),
        do: {:neow, key}
  end

  defp room_actions(%{phase: :event} = run) do
    case RunEvent.actions(run.event, run.items, run.character) do
      [] -> [:finish_room]
      actions -> actions
    end
  end

  defp room_actions(%{phase: :event_combat}), do: [:begin_combat]

  defp room_actions(%{phase: :daily_draft, draft: draft}),
    do: Enum.with_index(draft.stock, fn _, index -> {:draft_card, index} end)

  defp room_actions(%{phase: :daily_preview}), do: [:finish_daily_preview]

  defp room_actions(%{phase: :entry} = run) do
    quick =
      for target <- [:city, :beyond, :ending],
          run.neow_complete and run.region == :exordium,
          Map.has_key?(run.maps, target),
          do: {:quick_start, target}

    [{:enter_room, map(run).start} | quick]
  end

  defp room_actions(%{phase: :encounter} = run) do
    if encounter_keys(run) == [], do: [], else: [:begin_combat]
  end

  defp room_actions(%{phase: :room} = run) do
    if current_room(run) == :campfire, do: campfire_actions(run), else: [:finish_room]
  end

  defp room_actions(%{phase: :travel} = run) do
    paths = RunMap.exits(map(run), run.position)
    moves = Enum.map(paths, &{:enter_room, &1})
    row = RunMap.room!(map(run), run.position).row + 1

    overrides =
      for key <- run.items.order,
          paths != [],
          RunItems.can_ignore_path?(run.items, key),
          target <- RunMap.above(map(run), run.position),
          target not in paths,
          RunMap.room!(map(run), target).row == row,
          do: {:ignore_path, key, target}

    moves ++ overrides
  end

  defp room_actions(%{phase: :boss_defeated} = run) do
    region = next_region(run.region)

    may_enter =
      region in [:city, :beyond] or
        (region == :ending and run.act_four_unlocked and @act_keys -- run.act_keys == [])

    advance =
      if may_enter and Map.has_key?(run.maps, region),
        do: [:advance_region],
        else: []

    [:end_run | advance]
  end

  defp campfire_actions(%{items: items} = run) do
    rest =
      if RunItems.policy?(items, :block_rest) or :night_terrors in run.daily,
        do: [],
        else: [:rest]

    smith =
      if RunItems.policy?(items, :block_smith) do
        []
      else
        for copy <- items.deck,
            Catalog.card!(items.catalog, items.state, copy).upgrade,
            do: {:smith, copy}
      end

    recall = if run.act_four_unlocked and :ruby not in run.act_keys, do: [:recall], else: []

    case rest ++ smith ++ recall do
      [] -> [:finish_room]
      actions -> actions
    end
  end

  defp daily_actions(%{daily_transform: true}), do: [:daily_transform]
  defp daily_actions(_run), do: []

  defp sapphire_actions(run) do
    if run.act_four_unlocked and current_room(run) in [:elite, :treasure] and
         :sapphire not in run.act_keys and RunRewards.available?(run.rewards, :relic),
       do: [:claim_sapphire],
       else: []
  end

  defp apply_action(run, :daily_transform) do
    {items, rng} = RunItems.random_transform(run.items, run.rng)
    %{run | items: items, rng: rng, daily_transform: false}
  end

  defp apply_action(run, :finish_daily_preview), do: %{run | specialized: [], phase: :entry}

  defp apply_action(run, {:activate_relic, key}),
    do: %{run | items: RunItems.activate(run.items, key)}

  defp apply_action(run, {:draft_card, index}) do
    {draft, items} = Daily.pick(run.draft, run.items, index)
    %{run | items: items, draft: draft, phase: if(draft, do: :daily_draft, else: :entry)}
  end

  defp apply_action(run, :recall), do: gain_key(%{run | phase: :travel}, :ruby)

  defp apply_action(run, :claim_sapphire) do
    {rewards, items} = RunRewards.step(run.rewards, run.items, {:skip_reward, :relic})
    gain_key(%{run | items: items, rewards: rewards}, :sapphire)
  end

  defp apply_action(run, {:neow, key}), do: %{run | opening: RunEvent.choose(run.opening, key)}

  defp apply_action(run, {:event, key}), do: choose_event(run, key, nil)
  defp apply_action(run, {:event, key, payment}), do: choose_event(run, key, payment)

  defp apply_action(run, {:event_reward_sources, sources}) do
    {event, items} = RunEvent.choose_sources(run.event, run.items, run.character, sources)
    %{run | event: event, items: items}
  end

  defp apply_action(run, {:quick_start, target}) do
    opening = RunEvent.script("quick_start", Spire.QuickStart.rules(target))
    %{run | opening: opening, quick_start: target, phase: :quick_start}
  end

  defp apply_action(run, {:shop, action}) do
    {shop, items} = Merchant.step(run.shop, run.items, action, run.ascension)
    updated = %{run | shop: shop, items: items}

    cond do
      shop ->
        updated

      run.quick_start ->
        keys = if run.quick_start == :ending, do: Enum.sort(@act_keys), else: run.act_keys
        enter_region(%{updated | quick_start: nil, act_keys: keys}, run.quick_start)

      true ->
        %{updated | phase: :travel}
    end
  end

  defp apply_action(run, {:item, action}) do
    items = RunItems.step(run.items, action)

    case items.room_jump do
      nil ->
        %{run | items: items}

      target ->
        run = run |> Map.put(:items, %{items | room_jump: nil}) |> complete_event()
        run = apply_daily_event_damage(run)

        if State.actor!(run.items.state, run.items.owner).hp > 0,
          do: enter_room(run, target),
          else: %{run | phase: :lost}
    end
  end

  defp apply_action(run, {verb, _kind} = action)
       when verb in [:reveal_reward, :claim_reward, :skip_reward] do
    {rewards, items} = RunRewards.step(run.rewards, run.items, action)
    %{run | rewards: rewards, items: items}
  end

  defp apply_action(run, {:claim_reward, _, _} = action) do
    {rewards, items} = RunRewards.step(run.rewards, run.items, action)
    %{run | rewards: rewards, items: items}
  end

  defp apply_action(run, {:reveal_reward, kind, sources}) do
    {rewards, items} =
      RunRewards.step(run.rewards, run.items, {:reveal_reward, kind, run.character, sources})

    %{run | rewards: rewards, items: items}
  end

  defp apply_action(run, {:discard_for_reward, index}) do
    {state, _} = PotionInventory.discard(run.items.state, run.items.owner, index)
    put_in(run.items.state, state)
  end

  defp apply_action(run, {op, _index} = action)
       when op in [:claim_bonus_potion, :skip_bonus_potion] do
    {rewards, items} = RunRewards.step(run.rewards, run.items, action)
    %{run | rewards: rewards, items: items}
  end

  defp apply_action(run, {:enter_room, room}), do: enter_room(run, room)

  defp apply_action(run, {:ignore_path, key, room}) do
    enter_room(%{run | items: RunItems.spend_path_charge(run.items, key)}, room)
  end

  defp apply_action(run, :finish_room), do: %{complete_event(run) | phase: :travel}
  defp apply_action(run, :end_run), do: %{run | phase: :won}

  defp apply_action(run, :advance_region), do: enter_region(run, next_region(run.region))

  defp apply_action(run, :rest),
    do: %{run | phase: :travel, items: RunItems.rest(run.items, Quantity.literal(:hp, 3))}

  defp apply_action(run, {:smith, copy}),
    do: %{run | phase: :travel, items: RunItems.smith(run.items, copy)}

  defp apply_action(run, :begin_combat) do
    {key, run} = draw_encounter(run)
    {encounter, pools, rng} = Encounters.prepare(key, run.ascension, run.enemy_pools, run.rng)

    encounter =
      case run.event_encounter do
        %{combat_reward: reward} when not is_nil(reward) -> %{encounter | reward: reward}
        _ -> encounter
      end

    {seed, rng} = RNG.next53(rng)
    burn = CardSupply.shared_status(Cards.Burn.base())
    count = if burning_elite?(run), do: 2, else: 0
    temporary = List.duplicate(burn, count)
    supply = List.duplicate(Cards.Dazed.base(), 10) ++ List.duplicate(burn, 36 - count)

    {items, combat} =
      RunItems.begin_encounter(run.items, encounter,
        seed: seed,
        temporary_cards: temporary,
        supply_cards: supply
      )

    {combat, _trace} = Combat.start(combat)

    %{
      run
      | items: items,
        rng: rng,
        phase: :combat,
        combat: combat,
        enemy_pools: pools
    }
  end

  defp apply_action(run, {:combat, action}) do
    {combat, _trace} = Combat.step(run.combat, action)
    %{run | combat: combat}
  end

  defp apply_action(run, :open_combat_item) do
    %{run | items: RunItems.open_combat_item(run.items, run.combat)}
  end

  defp apply_action(run, {:combat_item, action}) do
    {items, combat, _trace} = RunItems.step_combat_item(run.items, run.combat, action)
    %{run | items: items, combat: combat}
  end

  defp apply_action(run, :resume_combat_item) do
    {items, combat} = RunItems.resume_combat_item(run.items, run.combat)
    %{run | items: items, combat: combat}
  end

  defp apply_action(run, :finish_combat) do
    items = RunItems.finish_combat(run.items, run.combat, carry_potion_offers: true)
    run = %{run | enemy_pools: %{}}

    if run.combat.phase == :lost do
      conclude_lost_combat(%{run | items: items}, [])
    else
      kind = combat_reward_room(run)
      {items, rewards} = RunRewards.encounter(items, kind, run.region, run.daily)
      items = if :terminal in run.daily, do: lose_run_hp(items, 1), else: items
      run = return_encounter(%{run | items: items})

      if State.actor!(items.state, items.owner).hp == 0,
        do: conclude_lost_combat(run, rewards.bonus_potions),
        else: conclude_won_combat(run, kind, rewards)
    end
  end

  defp conclude_lost_combat(run, bonus_potions) do
    items = RunRewards.discard_encounter(run.items, bonus_potions)
    %{run | items: items, combat: nil, active_encounter: nil, event_encounter: nil, phase: :lost}
  end

  defp combat_reward_room(%{event_encounter: %{encounter_room: true, encounter: kind}}), do: kind
  defp combat_reward_room(run), do: current_room(run)

  defp conclude_won_combat(run, kind, rewards) do
    next = %{
      run
      | rewards: rewards,
        combat: nil,
        event_encounter: nil,
        daily_transform: :insanity in run.daily,
        phase: :travel
    }

    next = if burning_elite?(run), do: gain_key(next, :emerald), else: next
    if kind == :boss, do: boss_defeated(next), else: next
  end

  defp enter_region(run, region) do
    items = run.items
    actor = State.actor!(items.state, items.owner)
    hp = if run.ascension >= 6, do: min(actor.hp + 4, actor.max_hp), else: actor.max_hp
    state = State.put_actor(items.state, items.owner, %{actor | hp: hp})

    {decks, rng} =
      if region in [:city, :beyond],
        do: RunDecks.shuffle_normal(items.decks, run.rng),
        else: {items.decks, run.rng}

    %{
      run
      | items: %{items | state: state, decks: decks, room_targets: []},
        rng: rng,
        phase: :entry,
        region: region,
        position: nil,
        floor: 0,
        maps_revealed: [],
        bosses_defeated: 0,
        enemy_pools: %{}
    }
    |> prepare_map()
    |> deal_encounters()
    |> deal_events()
  end

  defp boss_defeated(run) do
    count = run.bosses_defeated + 1

    phase =
      if run.region == :beyond and run.ascension >= 13 and count == 1,
        do: :encounter,
        else: :boss_defeated

    %{run | bosses_defeated: count, phase: phase}
  end

  defp enter_room(run, position) do
    room = RunMap.room!(map(run), position)
    items = RunItems.room_targets(run.items, RunMap.above(map(run), position))

    {shop, items} = if room.kind == :shop, do: open_merchant(run, items), else: {nil, items}

    {phase, items} =
      case room.kind do
        kind when kind in [:combat, :elite, :boss] -> {:encounter, items}
        :event when run.region != :ending -> {:event_entry, RunItems.enter_event(items)}
        _ -> {:room, items}
      end

    %{
      run
      | items: items,
        shop: shop,
        position: position,
        floor: run.floor + 1,
        phase: phase,
        rewards: RunRewards.new(if room.kind == :treasure, do: [relic: 1], else: []),
        maps_revealed: Enum.uniq([position | run.maps_revealed])
    }
  end

  defp start_opening(run, :daily) do
    {items, rng} =
      if Enum.any?(run.daily, &(&1 in [:all_star, :prismatic_shard])),
        do: RunDecks.ensure_colorless(run.items, run.rng),
        else: {run.items, run.rng}

    opening = RunEvent.script("daily", Daily.starting_rules(run.daily))
    settle_opening(%{run | items: items, rng: rng, opening: opening, phase: :daily_opening})
  end

  defp start_opening(run, false), do: run

  defp start_opening(run, true) do
    {opening, rng} = Neow.draw(run.items, run.rng, run.colorless_unlocked)
    items = RunItems.open_card_offer(run.items, :normal, 3)
    settle_opening(%{run | phase: :opening_start, items: items, opening: opening, rng: rng})
  end

  defp settle_opening(%{phase: :opening_start} = run) do
    if RunItems.settled?(run.items) do
      {opening, rng} =
        if run.opening,
          do: {run.opening, run.rng},
          else: Neow.draw(run.items, run.rng, run.colorless_unlocked)

      %{run | opening: opening, rng: rng, phase: :opening_choice}
    else
      run
    end
  end

  defp settle_opening(%{phase: :opening_choice} = run) do
    case RunEvent.advance(run.opening, run.items, run.rng) do
      {:waiting, event, items, rng} ->
        %{run | opening: event, items: items, rng: rng}

      {:done, _event, items, rng} ->
        %{run | opening: nil, items: items, rng: rng, phase: :entry, neow_complete: true}
    end
  end

  defp settle_opening(%{phase: :daily_opening} = run) do
    case RunEvent.advance(run.opening, run.items, run.rng) do
      {:waiting, event, items, rng} ->
        %{run | opening: event, items: items, rng: rng}

      {:done, _event, items, rng} ->
        {items, specialized, draft, rng} =
          Daily.start_variants(items, run.daily, rng, run.daily_outcomes)

        phase =
          cond do
            draft -> :daily_draft
            specialized != [] -> :daily_preview
            true -> :entry
          end

        %{
          run
          | opening: nil,
            items: items,
            rng: rng,
            phase: phase,
            draft: draft,
            specialized: specialized,
            daily_outcomes: %{specialized_card: nil, sealed_rarities: nil}
        }
    end
  end

  defp settle_opening(%{phase: :quick_start} = run) do
    case RunEvent.advance(run.opening, run.items, run.rng) do
      {:waiting, event, items, rng} ->
        %{run | opening: event, items: items, rng: rng}

      {:done, _event, items, rng} ->
        {shop, items} = open_merchant(run, items)
        %{run | opening: nil, items: items, rng: rng, phase: :quick_shop, shop: shop}
    end
  end

  defp settle_opening(run), do: run

  defp choose_event(run, key, payment) do
    if run.event.skip_option == key do
      event = run.event.definition.key
      run |> recycle_event() |> draw_event([event])
    else
      %{run | event: RunEvent.choose(run.event, key, payment)}
    end
  end

  defp settle_event(%{phase: :event_entry} = run) do
    if RunItems.settled?(run.items), do: draw_event(run, []), else: run
  end

  defp settle_event(%{phase: :event} = run) do
    case RunEvent.advance(run.event, run.items, run.rng) do
      {:waiting, event, items, rng} ->
        %{run | event: event, items: items, rng: rng}

      {:done, %{option: option} = event, items, rng} ->
        run = complete_event(%{run | items: items, rng: rng, event: event})
        finish_event(run, option)
    end
  end

  defp settle_event(run), do: run

  defp settle_daily_event(run) do
    if run.daily_event and run.phase == :travel and is_nil(run.shop) and
         RunItems.settled?(run.items) and RunRewards.empty?(run.rewards) and
         not run.daily_transform,
       do: apply_daily_event_damage(run),
       else: run
  end

  defp apply_daily_event_damage(%{daily_event: true} = run),
    do: %{run | items: lose_run_hp(run.items, 2), daily_event: false}

  defp apply_daily_event_damage(run), do: run

  defp lose_run_hp(items, amount),
    do:
      RunItems.resolve_effects(items, [Effect.lose_hp(items.owner, Quantity.literal(:hp, amount))])

  defp finish_event(run, %{opens_shop: true}) do
    {shop, items} = open_merchant(run, run.items)
    %{run | shop: shop, items: items, phase: :room}
  end

  defp finish_event(run, %{encounter: nil}), do: %{run | phase: :travel}
  defp finish_event(run, option), do: %{run | event_encounter: option, phase: :event_combat}

  defp open_merchant(run, items), do: Merchant.open(items, colorless: run.colorless_unlocked)

  defp draw_event(run, skipped) do
    keys = Map.fetch!(run.event_decks, run.region)

    case Enum.split_while(keys, &(&1 in skipped)) do
      {_, []} ->
        %{run | event: nil, phase: :room}

      {before, [key | rest]} ->
        definition = Events.fetch!(key)
        run = put_in(run.event_decks[run.region], before ++ rest)
        skip = skip_first_event?(run, definition)

        if skip and is_nil(definition.first_skip_option) do
          run = update_in(run.event_decks[run.region], &(&1 ++ [key]))
          draw_event(run, [key | skipped])
        else
          option = if skip, do: definition.first_skip_option
          {event, rng} = RunEvent.reveal(definition, run.items, run.rng, option)

          available =
            for kind <- [:combat, :elite],
                get_in(run.encounter_decks, [run.region, kind]) not in [nil, []],
                do: kind

          %{
            run
            | event: %{event | modifiers: run.daily, available_encounters: available},
              phase: :event,
              rng: rng
          }
        end
    end
  end

  defp skip_first_event?(%{region: :exordium} = run, %{first_floor_skip: true} = definition) do
    if definition.first_skip_option do
      run.floor == 2
    else
      not Enum.any?(run.maps_revealed, fn key ->
        key != run.position and RunMap.room!(map(run), key).kind == :event
      end)
    end
  end

  defp skip_first_event?(_run, _definition), do: false

  defp recycle_event(run) do
    key = run.event.definition.key
    run = update_in(run.event_decks[run.region], &(&1 ++ [key]))
    %{run | event: nil}
  end

  defp complete_event(%{event: nil} = run), do: run

  defp complete_event(run),
    do: %{recycle_event(run) | daily_event: :deadly_events in run.daily}

  defp deal_events(run) do
    if Map.has_key?(run.event_decks, run.region) do
      run
    else
      {cards, rng} = Events.deal(run.region, run.ascension, run.colorless_unlocked, run.rng)
      %{run | rng: rng, event_decks: Map.put(run.event_decks, run.region, cards)}
    end
  end

  defp draw_encounter(%{event_encounter: %{encounter: keys}} = run) when is_list(keys) do
    {value, rng} = RNG.random(run.rng)
    {Enum.fetch!(keys, trunc(value * length(keys))), %{run | rng: rng}}
  end

  defp draw_encounter(run) do
    kind = encounter_kind(run)
    [key | remaining] = get_in(run.encounter_decks, [run.region, kind])
    remaining = if kind == :boss, do: Enum.reject(remaining, &(&1 == key)), else: remaining
    run = put_in(run.encounter_decks[run.region][kind], remaining)
    active = if kind in [:combat, :elite, :boss], do: {kind, key}
    {key, %{run | active_encounter: active}}
  end

  defp return_encounter(%{active_encounter: nil} = run), do: run
  defp return_encounter(%{active_encounter: {:boss, _}} = run), do: %{run | active_encounter: nil}

  defp return_encounter(%{active_encounter: {kind, key}} = run) do
    run = update_in(run.encounter_decks[run.region][kind], &(&1 ++ [key]))
    %{run | active_encounter: nil}
  end

  defp gain_key(run, key), do: %{run | act_keys: Enum.sort(Enum.uniq([key | run.act_keys]))}

  defp burning_elite?(run), do: RunMap.room!(map(run), run.position).burning

  defp prepare_map(run) do
    {map, rng} =
      if run.act_four_unlocked and :emerald not in run.act_keys,
        do: RunMap.mark_burning_elite(map(run), run.rng),
        else: {RunMap.clear_burning_elites(map(run)), run.rng}

    %{run | maps: Map.put(run.maps, run.region, map), rng: rng}
  end

  defp deal_encounters(run) do
    if Map.has_key?(run.encounter_decks, run.region) do
      run
    else
      {decks, rng} = RunEncounterDeck.deal(run.region, run.ascension, run.rng)
      %{run | rng: rng, encounter_decks: Map.put(run.encounter_decks, run.region, decks)}
    end
  end

  defp apply_ascension_start(run) do
    items = run.items
    owner = items.owner
    actor = State.actor!(items.state, owner)
    max_hp = actor.max_hp - if(run.ascension >= 2, do: 1, else: 0)
    hp = max_hp - if(run.ascension >= 9, do: 1, else: 0)
    if hp < 1, do: raise(ArgumentError, "starting HP must be positive")

    inventory = PotionInventory.get(items.state, owner)

    state =
      items.state
      |> State.put_actor(owner, %{actor | max_hp: max_hp, hp: hp})
      |> PotionInventory.put(owner, PotionInventory.for_ascension(inventory.items, run.ascension))

    {state, deck} =
      if run.ascension >= 5 do
        {state, copy} = Catalog.instantiate(state, items.catalog, Cards.fetch!("BGAscendersBane"))
        {state, [copy | items.deck]}
      else
        {state, items.deck}
      end

    %{run | items: %{items | state: state, deck: deck}}
  end

  defp next_region(:exordium), do: :city
  defp next_region(:city), do: :beyond
  defp next_region(:beyond), do: :ending
  defp next_region(:ending), do: nil

  defp encounter_keys(run),
    do: get_in(run.encounter_decks, [run.region, encounter_kind(run)]) || []

  defp encounter_kind(%{event_encounter: %{encounter: kind}}), do: kind

  defp encounter_kind(run) do
    kind = current_room(run)

    if kind == :combat and run.region == :exordium and run.floor == 1 and
         get_in(run.encounter_decks, [:exordium, :first]) not in [nil, []],
       do: :first,
       else: kind
  end

  defp map(run), do: Map.fetch!(run.maps, run.region)
  defp current_room(%{position: nil}), do: nil
  defp current_room(run), do: RunMap.room!(map(run), run.position).kind
end
