defmodule Spire.Run do
  @moduledoc """
  Solo run scheduler. The struct is private simulation data. Use observe/1 for
  player-visible state and step/2 for checked transitions.
  """

  alias Spire.{Combat, PotionInventory, RNG, RunEncounterDeck, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.{Cards, Encounters}
  alias Spire.{Catalog, Merchant, Quantity, RunDecks, RunRewards}

  @regions [:exordium, :city, :beyond, :ending]
  @act_keys [:ruby, :sapphire, :emerald]

  @enforce_keys [:items, :maps, :rng]
  defstruct [
    :items,
    :maps,
    :rng,
    :position,
    :combat,
    :shop,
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

  def new(%RunItems{} = items, maps, options \\ []) when is_map(maps) do
    run = %__MODULE__{
      items: items,
      maps: maps,
      rng: RNG.new(Keyword.get(options, :seed, 0)),
      ascension: Keyword.get(options, :ascension, 0),
      uncertain_future: Keyword.get(options, :uncertain_future, false),
      encounter_decks: Keyword.get(options, :encounter_decks, %{}),
      act_four_unlocked: Keyword.get(options, :act_four_unlocked, false),
      act_keys: Enum.sort(Keyword.get(options, :act_keys, []))
    }

    unless run.ascension in 0..20 and is_boolean(run.uncertain_future) and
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

    %{run | maps: maps} |> prepare_map() |> apply_ascension_start() |> deal_encounters()
  end

  def observe(%__MODULE__{} = run) do
    %{
      region: run.region,
      ascension: run.ascension,
      bosses_defeated: run.bosses_defeated,
      act_keys: run.act_keys,
      act_four_unlocked: run.act_four_unlocked,
      position: run.position,
      room: current_room(run),
      map: RunMap.observe(map(run), run.maps_revealed, run.uncertain_future),
      phase: run.phase,
      items: RunItems.observe(run.items),
      rewards: RunRewards.observe(run.rewards),
      combat: if(run.combat, do: Combat.observe(run.combat)),
      shop: if(run.shop, do: Merchant.observe(run.shop, run.ascension)),
      legal_actions: legal_actions(run)
    }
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

      combat.phase in [:won, :lost] and PotionInventory.offers(combat.state, items.owner) == [] ->
        [:finish_combat | Enum.map(Combat.legal_actions(combat), &{:combat, &1})]

      true ->
        Enum.map(Combat.legal_actions(combat), &{:combat, &1})
    end
  end

  def legal_actions(%{items: items} = run) do
    item_actions = Enum.map(RunItems.legal_actions(items), &{:item, &1})

    cond do
      not RunItems.settled?(items) ->
        item_actions

      not RunRewards.empty?(run.rewards) ->
        sapphire_actions(run) ++ RunRewards.legal_actions(run.rewards, items) ++ item_actions

      run.shop ->
        Enum.map(Merchant.legal_actions(run.shop, items, run.ascension), &{:shop, &1}) ++
          item_actions

      true ->
        room_actions(run) ++ item_actions
    end
  end

  def step(%__MODULE__{} = run, action) do
    unless action in legal_actions(run), do: raise(ArgumentError, "illegal run action")
    updated = apply_action(run, action)

    if updated.phase != :combat and State.actor!(updated.items.state, updated.items.owner).hp == 0,
      do: %{updated | phase: :lost},
      else: updated
  end

  defp room_actions(%{phase: :entry} = run), do: [{:enter_room, map(run).start}]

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
    rest = if RunItems.policy?(items, :block_rest), do: [], else: [:rest]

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

  defp sapphire_actions(run) do
    if run.act_four_unlocked and current_room(run) in [:elite, :treasure] and
         :sapphire not in run.act_keys and RunRewards.available?(run.rewards, :relic),
       do: [:claim_sapphire],
       else: []
  end

  defp apply_action(run, :recall), do: gain_key(%{run | phase: :travel}, :ruby)

  defp apply_action(run, :claim_sapphire) do
    {rewards, items} = RunRewards.step(run.rewards, run.items, {:skip_reward, :relic})
    gain_key(%{run | items: items, rewards: rewards}, :sapphire)
  end

  defp apply_action(run, {:shop, action}) do
    {shop, items} = Merchant.step(run.shop, run.items, action, run.ascension)
    %{run | shop: shop, items: items, phase: if(shop, do: :room, else: :travel)}
  end

  defp apply_action(run, {:item, action}) do
    items = RunItems.step(run.items, action)

    case items.room_jump do
      nil -> %{run | items: items}
      target -> enter_room(%{run | items: %{items | room_jump: nil}}, target)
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

  defp apply_action(run, {:discard_for_reward, index}) do
    {state, _} = PotionInventory.discard(run.items.state, run.items.owner, index)
    put_in(run.items.state, state)
  end

  defp apply_action(run, {:enter_room, room}), do: enter_room(run, room)

  defp apply_action(run, {:ignore_path, key, room}) do
    enter_room(%{run | items: RunItems.spend_path_charge(run.items, key)}, room)
  end

  defp apply_action(run, :finish_room), do: %{run | phase: :travel}
  defp apply_action(run, :end_run), do: %{run | phase: :won}

  defp apply_action(run, :advance_region) do
    region = next_region(run.region)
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
        maps_revealed: [],
        bosses_defeated: 0,
        enemy_pools: %{}
    }
    |> prepare_map()
    |> deal_encounters()
  end

  defp apply_action(run, :rest),
    do: %{run | phase: :travel, items: RunItems.rest(run.items, Quantity.literal(:hp, 3))}

  defp apply_action(run, {:smith, copy}),
    do: %{run | phase: :travel, items: RunItems.smith(run.items, copy)}

  defp apply_action(run, :begin_combat) do
    kind = current_room(run)
    [key | remaining] = encounter_keys(run)
    remaining = if kind == :boss, do: Enum.reject(remaining, &(&1 == key)), else: remaining
    {encounter, pools, rng} = Encounters.prepare(key, run.ascension, run.enemy_pools, run.rng)
    {seed, rng} = RNG.next53(rng)
    temporary = if burning_elite?(run), do: List.duplicate(Cards.fetch!("BGBurn"), 2), else: []

    {items, combat} =
      RunItems.begin_encounter(run.items, encounter, seed: seed, temporary_cards: temporary)

    {combat, _trace} = Combat.start(combat)

    %{
      run
      | items: items,
        rng: rng,
        phase: :combat,
        combat: combat,
        encounter_decks: put_in(run.encounter_decks, [run.region, kind], remaining),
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
    items = RunItems.finish_combat(run.items, run.combat)

    if run.combat.phase == :lost do
      %{run | items: items, combat: nil, phase: :lost}
    else
      kind = current_room(run)
      {items, rewards} = RunRewards.encounter(items, kind, run.region)
      next = %{run | items: items, rewards: rewards, combat: nil, phase: :travel}
      next = if burning_elite?(run), do: gain_key(next, :emerald), else: next
      if kind == :boss, do: boss_defeated(next), else: next
    end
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

    {shop, items} = if room.kind == :shop, do: Merchant.open(items), else: {nil, items}

    {phase, items} =
      case room.kind do
        kind when kind in [:combat, :elite, :boss] -> {:encounter, items}
        :event -> {:room, RunItems.enter_event(items, ending_region: run.region == :ending)}
        _ -> {:room, items}
      end

    %{
      run
      | items: items,
        shop: shop,
        position: position,
        phase: phase,
        rewards: RunRewards.new(if room.kind == :treasure, do: [relic: 1], else: []),
        maps_revealed: Enum.uniq([position | run.maps_revealed])
    }
  end

  defp gain_key(run, key), do: %{run | act_keys: Enum.sort(Enum.uniq([key | run.act_keys]))}

  defp burning_elite?(run), do: RunMap.room!(map(run), run.position).burning

  defp prepare_map(run) do
    if not run.act_four_unlocked or :emerald in run.act_keys,
      do: %{run | maps: Map.update!(run.maps, run.region, &RunMap.clear_burning_elites/1)},
      else: run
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
    do: get_in(run.encounter_decks, [run.region, current_room(run)]) || []

  defp map(run), do: Map.fetch!(run.maps, run.region)
  defp current_room(%{position: nil}), do: nil
  defp current_room(run), do: RunMap.room!(map(run), run.position).kind
end
