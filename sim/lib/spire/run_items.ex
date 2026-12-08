defmodule Spire.RunItems do
  @moduledoc "Run-facing item hooks with physical rewards and explicit, resumable decisions."
  alias Spire.{
    Card,
    CardFilter,
    Catalog,
    Combat,
    Effect,
    Encounter,
    EncounterReward,
    Potion,
    PotionInventory,
    PotionReward,
    Program
  }

  alias Spire.{
    Die,
    DieControl,
    Power,
    PowerChange,
    Quantity,
    Relic,
    Resolver,
    RunItemEffect,
    RunItemHandoff,
    State,
    Zones
  }

  @enforce_keys [:state, :owner, :catalog, :deck]
  @foreign_decks %{
    ironclad: {:normal_ironclad, :rare_ironclad},
    silent: {:normal_silent, :rare_silent},
    defect: {:normal_defect, :rare_defect},
    watcher: {:normal_watcher, :rare_watcher}
  }
  @foreign_deck_kinds @foreign_decks |> Map.values() |> Enum.flat_map(&Tuple.to_list/1)
  defstruct [
    :state,
    :owner,
    :catalog,
    :deck,
    :pending,
    :room_jump,
    :combat_item,
    :active_encounter,
    encounter_sequence: 0,
    encounter_gold: 0,
    encounter_items: [],
    bottled: [],
    relics: %{},
    relic_history: MapSet.new(),
    order: [],
    decks: %{},
    queue: [],
    room_targets: []
  ]

  def new(%State{} = state, owner, %Catalog{} = catalog, deck, options \\ []) do
    unless State.actor!(state, owner).role == :player and is_list(deck) and
             Enum.uniq(deck) == deck,
           do: raise(ArgumentError, "invalid run item context")

    Enum.each(deck, &Catalog.card!(catalog, state, &1))

    run =
      struct!(
        __MODULE__,
        Keyword.merge(options, state: state, owner: owner, catalog: catalog, deck: deck)
      )

    unless Enum.all?(run.bottled, &(&1 in deck)),
      do: raise(ArgumentError, "invalid bottled cards")

    unless is_integer(run.encounter_sequence) and run.encounter_sequence >= 0 and
             (is_nil(run.active_encounter) or
                (run.active_encounter == run.encounter_sequence and run.encounter_sequence > 0)),
           do: raise(ArgumentError, "invalid active run encounter")

    unless is_integer(run.encounter_gold) and run.encounter_gold >= 0 and
             is_list(run.encounter_items) and
             run.encounter_items ==
               Enum.filter(EncounterReward.item_kinds(), &(&1 in run.encounter_items)),
           do: raise(ArgumentError, "invalid pending encounter rewards")

    run
  end

  def begin_combat(run, enemies, order, enemy_rules, options \\ []) do
    ready_for_combat!(run)
    {state, options} = combat_state(run, enemies, options)
    Combat.new(state, run.catalog, run.owner, order, enemy_rules, options)
  end

  @doc "Starts a prepared named encounter and returns the run and combat to finish together."
  def begin_encounter(run, %Encounter{} = encounter, options \\ []) do
    ready_for_combat!(run)
    {state, options} = combat_state(run, %{}, options)
    ordinal = run.encounter_sequence + 1

    combat =
      Encounter.combat(
        encounter,
        state,
        run.catalog,
        run.owner,
        Keyword.put(options, :run_encounter, ordinal)
      )

    {%{run | active_encounter: ordinal, encounter_sequence: ordinal}, combat}
  end

  defp ready_for_combat!(run) do
    ready!(run)
    if run.active_encounter, do: raise(ArgumentError, "finish the active run encounter first")
  end

  defp combat_state(run, enemies, options) do
    {seed, options} = Keyword.pop(options, :seed, 0)
    {supply, options} = Keyword.pop(options, :supply, [])
    {temporary, options} = Keyword.pop(options, :temporary_cards, [])
    {supply_cards, options} = Keyword.pop(options, :supply_cards, [])
    {carry_event_die_uses, options} = Keyword.pop(options, :carry_event_die_uses, false)
    player = State.actor!(run.state, run.owner)

    state = State.new(Map.put(enemies, run.owner, player), seed)

    state = %{
      state
      | card_instances: Map.take(run.state.card_instances, run.deck ++ supply),
        next_card_instance: run.state.next_card_instance
    }

    state = copy_player_resources(state, run.state, run.owner)

    state =
      if carry_event_die_uses do
        ids =
          for %Relic{die_control: control, key: key} <- owned_relics(run),
              control,
              do: PowerChange.item_key(:relic, key)

        %{state | die_control_uses: Map.take(run.state.die_control_uses, ids)}
      else
        state
      end

    {temporary, state} = instantiate_cards(state, run.catalog, temporary)
    {supplied, state} = instantiate_cards(state, run.catalog, supply_cards)
    zones = Zones.new(draw: run.deck ++ temporary, supply: supply ++ supplied)
    state = State.put_zones(state, run.owner, zones)

    {state, Keyword.put(options, :relics, owned_relics(run))}
  end

  defp instantiate_cards(state, catalog, cards) do
    Enum.map_reduce(cards, state, fn card, state ->
      {state, copy} = Catalog.instantiate(state, catalog, card)
      {copy, state}
    end)
  end

  def finish_combat(run, combat, options \\ [])

  def finish_combat(run, %Combat{phase: outcome} = combat, options)
      when outcome in [:won, :lost] do
    ready!(run)

    unless combat.player == run.owner and
             (Keyword.get(options, :carry_potion_offers, false) or
                PotionInventory.offers(combat.state, run.owner) == []),
           do: raise(ArgumentError, "resolve combat potion offers first")

    unless run.active_encounter == combat.run_encounter,
      do: raise(ArgumentError, "combat does not match the active run encounter")

    if combat.encounter_reward && is_nil(combat.run_encounter),
      do: raise(ArgumentError, "start rewarded encounters through begin_encounter")

    state = copy_player_resources(run.state, combat.state, run.owner)
    actor = State.actor!(state, run.owner)

    actor = %{
      actor
      | block: 0,
        energy: 0,
        strength: 0,
        weak: 0,
        vulnerable: 0,
        miracles: 0,
        orbs: [],
        hp_lost_this_turn: 0,
        hp_loss_cap_remaining: nil
    }

    state = state |> State.put_actor(run.owner, actor) |> State.put_stance(run.owner, :neutral)
    run = %{run | state: state, active_encounter: nil}

    if outcome == :won and combat.encounter_reward do
      reward = combat.encounter_reward
      %{run | encounter_gold: reward.gold, encounter_items: EncounterReward.items(reward)}
    else
      run
    end
  end

  def open_combat_item(
        run,
        %Combat{state: %{run_item_request: %RunItemHandoff{} = request}} = combat
      ) do
    ready!(run)

    unless combat.player == run.owner and request.owner == run.owner and is_nil(run.combat_item),
      do: raise(ArgumentError, "combat item is already open or has a different owner")

    run = %{
      run
      | state: copy_player_resources(run.state, combat.state, run.owner),
        combat_item: request
    }

    run |> apply_rule(request.effect) |> advance()
  end

  @doc "Lets a paused combat resolve current card choices and owned potion uses inside a purchase."
  def combat_item_actions(run, %Combat{} = combat) do
    {combat, _frames} = unsuspended_item_combat(run, combat)
    run_actions = legal_actions(run)

    cond do
      combat.state.pending_choice || combat.state.reactions.pending != [] ->
        Combat.legal_actions(combat)

      run.pending || PotionInventory.offers(run.state, run.owner) == [] ->
        run_actions

      true ->
        Enum.uniq(
          run_actions ++ Enum.filter(Combat.legal_actions(combat), &match?({:use_potion, _}, &1))
        )
    end
  end

  def step_combat_item(run, %Combat{} = blocked_combat, action) do
    unless action in combat_item_actions(run, blocked_combat),
      do: raise(ArgumentError, "illegal action during combat item purchase")

    {combat, frames} = unsuspended_item_combat(run, blocked_combat)
    request = run.combat_item

    if combat.state.pending_choice || combat.state.reactions.pending != [] ||
         (is_nil(run.pending) and match?({:use_potion, _}, action) and
            action in Combat.legal_actions(combat)) do
      {combat, trace} = Combat.step(combat, action)
      run = %{run | state: copy_player_resources(run.state, combat.state, run.owner)}

      state = %{
        combat.state
        | run_item_request: request,
          reaction_continuations: combat.state.reaction_continuations ++ frames
      }

      {run, %{combat | state: state}, trace}
    else
      {step(run, action), blocked_combat, []}
    end
  end

  defp unsuspended_item_combat(run, combat) do
    unless run.combat_item && run.combat_item == combat.state.run_item_request,
      do: raise(ArgumentError, "combat item request has not been opened")

    state = copy_player_resources(combat.state, run.state, run.owner)
    active = length(state.reaction_continuations) - run.combat_item.suspended_frames
    {current, suspended} = Enum.split(state.reaction_continuations, active)

    {%{combat | state: %{state | run_item_request: nil, reaction_continuations: current}},
     suspended}
  end

  def resume_combat_item(
        run,
        %Combat{state: %{run_item_request: %RunItemHandoff{} = request}} = combat
      ) do
    ready!(run)

    unless combat.player == run.owner and request.owner == run.owner and
             run.combat_item == request,
           do: raise(ArgumentError, "combat item's run decision has to be opened and resolved")

    state = copy_player_resources(combat.state, run.state, run.owner)
    installed = PowerChange.sources(state, run.owner) |> Map.new()

    state =
      Enum.reduce(owned_relics(run), state, fn relic, state ->
        if Map.has_key?(installed, PowerChange.item_key(:relic, relic.key)),
          do: state,
          else: Relic.install(state, run.owner, relic)
      end)

    {combat, _trace} = Combat.resume_run_item(%{combat | state: %{state | run_item_request: nil}})
    {%{run | combat_item: nil}, combat}
  end

  defp copy_player_resources(destination, source, owner) do
    before = State.actor!(destination, owner)
    after_actor = source |> State.actor!(owner) |> Map.take([:hp, :max_hp, :gold])
    destination = State.put_actor(destination, owner, struct!(before, after_actor))

    %{
      destination
      | potions: source.potions,
        potion_deck: source.potion_deck,
        potion_offers: source.potion_offers
    }
  end

  def equip(run, %Relic{} = relic, source \\ nil) when source in [nil, :relic, :boss] do
    ready!(run)
    run |> acquire_relic(relic, source) |> advance()
  end

  def rest(run, %Quantity{unit: :hp} = recovery) do
    ready!(run)
    if policy?(run, :block_rest), do: raise(ArgumentError, "Rest is blocked")
    run |> apply_rule(Effect.heal(run.owner, recovery)) |> dispatch(:rest)
  end

  def smith(run, copy) do
    ready!(run)
    if policy?(run, :block_smith), do: raise(ArgumentError, "Smith is blocked")
    unless copy in run.deck, do: raise(ArgumentError, "Smith requires an owned card")
    upgrade(run, copy)
  end

  def enter_event(run, options \\ []) do
    ready!(run)
    state = %{run.state | die: %Die{}, die_control_uses: %{}}
    run = %{run | state: state}
    if Keyword.get(options, :ending_region, false), do: run, else: dispatch(run, :event_entered)
  end

  def roll_event_die(run) do
    ready!(run)
    state = %{run.state | die: %Die{}}
    {state, _} = Resolver.resolve(state, Effect.roll_die(run.owner))
    state = PotionInventory.register_die_controls(state, run.owner)
    %{run | state: state, pending: %{kind: :event_die}}
  end

  def dispatch(run, event) when event in [:rest, :event_entered] do
    ready!(run)
    effects = Enum.flat_map(run.order, fn key -> hooks(run.relics[key].relic, event) end)
    advance(%{run | queue: effects})
  end

  def activate(run, key) do
    ready!(run)
    %{relic: relic} = entry = Map.fetch!(run.relics, key)
    rules = hooks(relic, :manual)
    if rules == [], do: raise(ArgumentError, "relic has no manual run action")

    if relic.consume_on == :manual do
      run = forget(run, key)
      advance(%{run | queue: rules ++ discard_rules(Map.get(entry, :source), relic)})
    else
      advance(%{run | queue: rules})
    end
  end

  def active_relics(run) do
    Enum.filter(run.order, fn key -> hooks(run.relics[key].relic, :manual) != [] end)
  end

  def payable_relic?(run, key) do
    case Map.get(run.relics, key) do
      %{relic: relic, charges: charges} -> relic.payment and (is_nil(charges) or charges > 0)
      nil -> false
    end
  end

  def pay_relic(run, key) do
    ready!(run)
    unless payable_relic?(run, key), do: raise(ArgumentError, "relic cannot be used as payment")

    discard_owned(run, key)
  end

  def can_ignore_path?(run, key) do
    case Map.get(run.relics, key) do
      %{relic: relic, charges: charges} when is_integer(charges) and charges > 0 ->
        Enum.any?(hooks(relic, :move), &match?(%RunItemEffect{op: :ignore_paths}, &1))

      _ ->
        false
    end
  end

  def spend_path_charge(run, key) do
    ready!(run)
    unless can_ignore_path?(run, key), do: raise(ArgumentError, "no map movement charge")
    spend_charge(run, key)
  end

  @doc "Map topology stays with the run scheduler; a portal may choose any supplied higher room."
  def room_targets(run, targets) when is_list(targets) do
    unless Enum.all?(targets, &is_binary/1), do: raise(ArgumentError, "room IDs must be strings")
    %{run | room_targets: Enum.uniq(targets)}
  end

  def owned_relics(run), do: Enum.map(run.order, &run.relics[&1].relic)

  def policy?(run, policy) do
    Enum.any?(owned_relics(run), fn relic ->
      Enum.any?(hooks(relic, :passive), &match?(%RunItemEffect{op: ^policy}, &1))
    end)
  end

  def observe(run) do
    %{
      state: State.observe(run.state),
      relics:
        Enum.map(run.order, fn key ->
          entry = run.relics[key]

          %{
            definition: Relic.mechanics(entry.relic),
            charges:
              if(entry.charges, do: Quantity.mechanics(Quantity.literal(:count, entry.charges)))
          }
        end),
      deck: Enum.map(run.deck, &{&1, Card.mechanics(Catalog.card!(run.catalog, run.state, &1))}),
      bottled: run.bottled,
      deck_counts: Map.new(run.decks, fn {kind, deck} -> {kind, length(deck)} end),
      encounter_rewards: %{
        gold: Quantity.mechanics(Quantity.literal(:gold, run.encounter_gold)),
        unrevealed: run.encounter_items
      },
      pending: observe_offer(run.pending, run),
      legal_actions: legal_actions(run)
    }
  end

  def legal_actions(run) do
    gold = if run.encounter_gold > 0, do: [:claim_gold, :skip_encounter_gold], else: []

    items =
      if is_nil(run.pending) and run.queue == [] and
           PotionInventory.offers(run.state, run.owner) == [] do
        Enum.flat_map(
          run.encounter_items,
          &[{:reveal_encounter_reward, &1}, {:skip_encounter_reward, &1}]
        )
      else
        []
      end

    gold ++ items ++ ordinary_actions(run)
  end

  defp ordinary_actions(%{pending: nil} = run) do
    potions = PotionInventory.available(run.state, run.owner, :outside_combat)

    if PotionInventory.offers(run.state, run.owner) == [],
      do: potions,
      else: PotionInventory.reward_actions(run.state, run.owner) ++ potions
  end

  defp ordinary_actions(%{
         pending: %{kind: :cards, candidates: cards, minimum: low, maximum: high}
       }),
       do: Enum.flat_map(low..high, &selections(cards, &1)) |> Enum.map(&{:choose_run_cards, &1})

  defp ordinary_actions(%{pending: %{kind: kind, cards: cards, minimum: minimum}} = run)
       when kind in [:normal, :rare, :relic, :colorless, :boss] do
    actions =
      for {item, index} <- Enum.with_index(cards),
          reward_claimable?(run, item),
          do: {:claim_run_reward, index}

    if minimum == 0 or actions == [], do: actions ++ [:skip_run_reward], else: actions
  end

  defp ordinary_actions(%{pending: %{kind: :gold}}), do: [:claim_gold, :skip_run_reward]

  defp ordinary_actions(%{pending: %{kind: :rooms, targets: rooms}}),
    do: Enum.map(rooms, &{:jump_room, &1})

  defp ordinary_actions(%{pending: %{kind: :event_die}} = run),
    do: DieControl.choices(run.state) ++ [:lock_event_die]

  defp ordinary_actions(%{pending: %{kind: :purchase_deck, decks: decks}}),
    do: Enum.map(decks, &{:select_item_deck, &1})

  defp ordinary_actions(%{pending: %{kind: :purchase, item: item}} = run) do
    gold = State.actor!(run.state, run.owner).gold

    if item.price && Quantity.evaluate(item.price, run.state) <= gold &&
         reward_claimable?(run, item),
       do: [:buy_item, :skip_item_purchase],
       else: [:skip_item_purchase]
  end

  def reward_claimable?(run, %Relic{key: key}), do: not Map.has_key?(run.relics, key)
  def reward_claimable?(_run, _item), do: true

  def step(run, action) do
    unless action in legal_actions(run), do: raise(ArgumentError, "illegal item reward action")
    run |> resolve(action) |> advance()
  end

  @doc "Whether all mandatory item decisions have been resolved."
  def settled?(run) do
    is_nil(run.pending) and run.queue == [] and run.encounter_gold == 0 and
      run.encounter_items == [] and PotionInventory.offers(run.state, run.owner) == []
  end

  @doc "Queue a room or run reward after any already scheduled effects."
  def resolve_effects(run, effects), do: advance(%{run | queue: run.queue ++ effects})

  def obtain_card(run, %Card{} = card, options \\ []) do
    ready!(run)

    card =
      if Keyword.get(options, :upgraded, false) and card.upgrade,
        do: Card.upgraded(card),
        else: card

    add_card(run, card)
  end

  def removable?(run, copy) do
    copy in run.deck and copy not in run.bottled and
      Catalog.card!(run.catalog, run.state, copy).purgeable
  end

  def preview_card(%Card{} = card, run, upgraded \\ false) do
    from_relic = not is_nil(run) and not is_nil(acquisition_upgrader(run, card))

    if card.upgrade && (upgraded or from_relic),
      do: Card.upgraded(card),
      else: card
  end

  def remove_card(run, copy) do
    ready!(run)
    unless removable?(run, copy), do: raise(ArgumentError, "card cannot be removed")
    remove(run, copy)
  end

  def reveal_reward_cards(run, kind, size) when kind in [:normal, :rare, :colorless],
    do: take_pack(run, kind, size)

  def foreign_decks(character), do: Map.fetch!(@foreign_decks, character)
  def foreign_deck_kinds, do: @foreign_deck_kinds

  def open_card_packs(run, packs) when packs > 0, do: offer_pack(run, :normal, packs, 3, 0)
  def open_card_packs(run, 0), do: run

  def open_card_offer(run, kind, amount, character \\ nil)

  def open_card_offer(run, kind, amount, nil) when kind in [:normal, :rare, :colorless],
    do: offer_pack(run, kind, 1, amount, 0)

  def open_card_offer(run, kind, amount, character) when kind in [:normal, :rare] do
    {normal, rare} = foreign_decks(character)
    source = if kind == :normal, do: normal, else: rare
    take_offer(run, kind, 1, amount, 0, source, rare)
  end

  def gain_rewards(run, :normal, count) do
    {cards, run} = take_pack(run, :normal, count)
    Enum.reduce(cards, run, fn {_source, card}, items -> add_card(items, card) end)
  end

  def gain_rewards(run, :rare, count) do
    {cards, run} = take(run, :rare, count)
    Enum.reduce(cards, run, &add_card(&2, &1))
  end

  def gain_rewards(run, :boss, count), do: offer_pack(run, :boss, count, 1, 1)

  def gain_rewards(run, :colorless, count) do
    {cards, run} = take(run, :colorless, count)
    Enum.reduce(cards, run, &add_card(&2, &1))
  end

  def transformable?(run, copy) do
    removable?(run, copy) and Catalog.card!(run.catalog, run.state, copy).kind != :curse
  end

  def upgrade_random(run, copies) do
    Enum.reduce(copies, run, &upgrade(&2, &1))
  end

  def return_reward_cards(run, cards) do
    decks =
      Enum.reduce(cards, run.decks, fn {source, card}, decks ->
        Map.update!(decks, source, &(&1 ++ [card]))
      end)

    %{run | decks: decks}
  end

  def redraw_for_purchase?(%Relic{} = relic) do
    Enum.any?(hooks(relic, :passive), &match?(%RunItemEffect{op: :redraw_for_purchase}, &1))
  end

  defp acquire_relic(run, relic, source) do
    cond do
      relic.inventory_marker ->
        run

      Map.has_key?(run.relics, relic.key) ->
        raise ArgumentError, "relic already owned"

      true ->
        run = %{run | relic_history: MapSet.put(run.relic_history, relic.key)}
        rules = hooks(relic, :equip) ++ hooks(relic, :after_relic_offers)

        if relic.consume_on == :equip do
          %{run | queue: rules ++ discard_rules(source, relic) ++ run.queue}
        else
          charges = if relic.charges, do: Quantity.evaluate(relic.charges, run.state)
          state = Relic.install(run.state, run.owner, relic)
          entry = %{relic: relic, charges: charges}
          entry = if source, do: Map.put(entry, :source, source), else: entry

          %{
            run
            | state: state,
              queue: rules ++ run.queue,
              relics: Map.put(run.relics, relic.key, entry),
              order: run.order ++ [relic.key]
          }
        end
    end
  end

  defp discard_rules(nil, _relic), do: []
  defp discard_rules(source, relic), do: [{:discard_relic, source, relic}]

  defp discard_owned(run, key) do
    entry = Map.fetch!(run.relics, key)
    run = forget(run, key)
    discard_relic(run, Map.get(entry, :source), entry.relic)
  end

  defp discard_relic(run, nil, _relic), do: run

  defp discard_relic(run, source, relic),
    do: %{run | decks: Map.update(run.decks, source, [relic], &(&1 ++ [relic]))}

  defp forget(run, key) do
    state = Relic.uninstall(run.state, run.owner, key)
    %{run | state: state, relics: Map.delete(run.relics, key), order: List.delete(run.order, key)}
  end

  defp hooks(relic, event),
    do: for(hook <- relic.run_hooks, hook.event == event, effect <- hook.effects, do: effect)

  defp ready!(run) do
    unless settled?(run), do: raise(ArgumentError, "resolve pending item decisions first")
  end

  defp advance(%{pending: pending} = run) when not is_nil(pending), do: run
  defp advance(%{queue: []} = run), do: run

  defp advance(%{queue: [rule | rest]} = run) do
    if PotionInventory.offers(run.state, run.owner) == [] do
      run = apply_rule(%{run | queue: rest}, rule)
      advance(run)
    else
      run
    end
  end

  defp apply_rule(run, {:discard_relic, source, relic}), do: discard_relic(run, source, relic)

  defp apply_rule(run, %module{} = effect) when module in [Effect, PotionReward] do
    bindings = %{self: run.owner, target: run.owner}

    {state, _} =
      Program.run(run.state, Program.bind_targets(effect, bindings), catalog: run.catalog)

    %{run | state: state}
  end

  defp apply_rule(run, %RunItemEffect{op: :set_max_hp} = rule) do
    max_hp = Quantity.evaluate(rule.amount, run.state)
    actor = State.actor!(run.state, run.owner)

    state =
      State.put_actor(run.state, run.owner, %{actor | max_hp: max_hp, hp: min(actor.hp, max_hp)})

    %{run | state: state}
  end

  defp apply_rule(run, %RunItemEffect{op: :gain_curses} = rule) do
    if policy?(run, :block_curses) do
      run
    else
      {cards, run} = take(run, :curse, Quantity.evaluate(rule.amount, run.state))
      Enum.reduce(cards, run, &add_card(&2, &1))
    end
  end

  defp apply_rule(run, %RunItemEffect{op: op} = rule)
       when op in [:remove_cards, :upgrade_cards, :transform_cards, :upgrade_first] do
    candidates = Enum.filter(run.deck, &eligible?(run, &1, rule))
    maximum = min(length(candidates), Quantity.evaluate(rule.amount, run.state))
    maximum = if op == :transform_cards, do: min(maximum, transform_capacity(run)), else: maximum

    cond do
      maximum == 0 ->
        run

      op == :upgrade_first ->
        upgrade(run, hd(candidates))

      true ->
        %{
          run
          | pending: %{
              kind: :cards,
              op: op,
              candidates: candidates,
              minimum: min(rule.minimum, maximum),
              maximum: maximum
            }
        }
    end
  end

  defp apply_rule(run, %RunItemEffect{op: :normal_packs} = rule) do
    packs = Quantity.evaluate(rule.amount, run.state)
    if packs > 0, do: offer_pack(run, :normal, packs, 3, rule.minimum), else: run
  end

  defp apply_rule(run, %RunItemEffect{op: :rare_offer} = rule) do
    offer_pack(run, :rare, 1, Quantity.evaluate(rule.amount, run.state), rule.minimum)
  end

  defp apply_rule(run, %RunItemEffect{op: :relic_offer} = rule),
    do: offer_pack(run, :relic, Quantity.evaluate(rule.amount, run.state), 1, rule.minimum)

  defp apply_rule(run, %RunItemEffect{op: :colorless_offer} = rule),
    do: offer_pack(run, :colorless, 1, Quantity.evaluate(rule.amount, run.state), rule.minimum)

  defp apply_rule(run, %RunItemEffect{op: :boss_offer} = rule),
    do: offer_pack(run, :boss, Quantity.evaluate(rule.amount, run.state), 3, rule.minimum)

  defp apply_rule(run, %RunItemEffect{op: :gold_offer, amount: amount}),
    do: %{run | pending: %{kind: :gold, amount: amount}}

  defp apply_rule(run, %RunItemEffect{op: :jump_rooms}) do
    if run.room_targets == [],
      do: run,
      else: %{run | pending: %{kind: :rooms, targets: run.room_targets}}
  end

  defp apply_rule(run, %RunItemEffect{op: :courier}) do
    relics = if Map.get(run.decks, :relic, []) == [], do: [], else: [:relic]

    potions =
      if run.state.potion_deck in [nil, []] or Power.blocks_gain?(run.state, run.owner, :potions),
        do: [],
        else: [:potion]

    decks = potions ++ relics
    if decks == [], do: run, else: %{run | pending: %{kind: :purchase_deck, decks: decks}}
  end

  defp eligible?(run, copy, rule) do
    card = Catalog.card!(run.catalog, run.state, copy)
    matches = is_nil(rule.filter) or CardFilter.evaluate(rule.filter, card)

    case rule.op do
      :remove_cards ->
        matches and card.purgeable and copy not in run.bottled

      :transform_cards ->
        matches and card.purgeable and card.kind != :curse and copy not in run.bottled

      _ ->
        matches and not is_nil(card.upgrade)
    end
  end

  defp add_card(run, card) do
    if card.kind == :curse and policy?(run, :block_curses) do
      run
    else
      {run, card} = upgrade_reward(run, card)
      {state, copy} = Catalog.instantiate(run.state, run.catalog, card)
      %{run | state: state, deck: run.deck ++ [copy]}
    end
  end

  defp upgrade_reward(run, %Card{upgrade: nil} = card), do: {run, card}

  defp upgrade_reward(run, card) do
    key = acquisition_upgrader(run, card)
    if key, do: {spend_charge(run, key), Card.upgraded(card)}, else: {run, card}
  end

  defp acquisition_upgrader(run, card) do
    Enum.find(run.order, fn key ->
      entry = run.relics[key]

      is_integer(entry.charges) and entry.charges > 0 and
        Enum.any?(hooks(entry.relic, :passive), fn
          %RunItemEffect{op: :upgrade_obtained, filter: filter} ->
            CardFilter.evaluate(filter, card)

          _ ->
            false
        end)
    end)
  end

  defp spend_charge(run, key) do
    entry = Map.fetch!(run.relics, key)
    remaining = entry.charges - 1

    if remaining == 0 and entry.relic.consume_on == :depletion,
      do: discard_owned(run, key),
      else: put_in(run.relics[key].charges, remaining)
  end

  defp upgrade(run, copy) do
    if Map.has_key?(run.state.card_instances, copy) do
      card = Card.upgraded(run.state.card_instances[copy])
      put_in(run.state.card_instances[copy], card)
    else
      upgrade = run.catalog |> Catalog.card!(copy) |> Card.upgraded()
      definitions = Map.put_new(run.catalog.definitions, upgrade.key, upgrade)
      catalog = Catalog.upgrade_copy(%{run.catalog | definitions: definitions}, copy)
      %{run | catalog: catalog}
    end
  end

  defp remove(run, copy) do
    card = Catalog.card!(run.catalog, run.state, copy)
    run = %{run | deck: List.delete(run.deck, copy)}

    if card.on_master_deck_remove do
      bindings = %{self: run.owner, target: run.owner}

      {state, _} =
        Program.run(run.state, Program.bind_targets(card.on_master_deck_remove, bindings),
          catalog: run.catalog
        )

      %{run | state: state}
    else
      run
    end
  end

  defp transform(run, copy) do
    case take_transform_card(run, length(Map.get(run.decks, :normal, []))) do
      {nil, run} -> run
      {card, run} -> run |> remove(copy) |> add_card(card)
    end
  end

  defp take_transform_card(run, 0), do: {nil, run}

  defp take_transform_card(run, remaining) do
    case take_pack(run, :normal, 1) do
      {[], run} -> take_transform_card(run, remaining - 1)
      {[{_source, card}], run} -> {card, run}
    end
  end

  defp take(run, kind, amount) do
    {revealed, kept} = Enum.split(Map.get(run.decks, kind, []), amount)
    {revealed, %{run | decks: Map.put(run.decks, kind, kept)}}
  end

  defp offer_pack(run, _kind, 0, _size, _minimum), do: run

  defp offer_pack(run, kind, packs, size, minimum) do
    take_offer(run, kind, packs, size, minimum, kind, :rare)
  end

  defp take_offer(run, kind, packs, size, minimum, source, rare) do
    {revealed, run} = take_pack(run, source, size, rare)
    freeze_pack(run, kind, packs, size, minimum, revealed)
  end

  defp freeze_pack(run, kind, packs, size, minimum, revealed) do
    if revealed == [] do
      run
    else
      {sources, cards} = Enum.unzip(revealed)

      %{
        run
        | pending: %{
            kind: kind,
            cards: cards,
            sources: sources,
            packs: packs,
            size: size,
            minimum: minimum
          }
      }
    end
  end

  defp take_pack(run, kind, size, rare \\ :rare) do
    {cards, run} = take(run, kind, size)

    {groups, run} =
      Enum.map_reduce(cards, run, fn
        :golden_ticket, run ->
          {cards, run} = take(run, rare, 1)
          decks = Map.update!(run.decks, kind, &(&1 ++ [:golden_ticket]))
          {Enum.map(cards, &{rare, &1}), %{run | decks: decks}}

        card, run ->
          {[{kind, card}], run}
      end)

    {List.flatten(groups), run}
  end

  @doc "Public upper bound for a Transform offer. Ticket positions and identities stay private."
  def transform_capacity(run) do
    case length(Map.get(run.decks, :normal, [])) do
      0 -> 0
      count -> count + length(Map.get(run.decks, :rare, []))
    end
  end

  defp resolve(run, {:die_control, id, choice}) do
    {state, _} = DieControl.use(run.state, run.owner, id, choice)
    %{run | state: state}
  end

  defp resolve(run, :lock_event_die) do
    {state, _} = DieControl.commit(run.state)
    {state, _} = PotionInventory.commit_die_control(state, run.owner)
    %{run | state: %{state | die: Die.lock(state.die)}, pending: nil}
  end

  defp resolve(run, {:select_item_deck, :potion}) do
    {potion, state} = PotionInventory.reveal_for_purchase(run.state)
    %{run | state: state, pending: %{kind: :purchase, item: potion}}
  end

  defp resolve(run, {:select_item_deck, :relic}) do
    count = length(run.decks.relic)
    reveal_relic_purchase(%{run | pending: nil}, count)
  end

  defp resolve(%{pending: %{item: %Potion{} = potion}} = run, :skip_item_purchase),
    do: %{run | pending: nil, state: PotionInventory.return_to_deck(run.state, potion)}

  defp resolve(%{pending: %{item: %Relic{} = relic}} = run, :skip_item_purchase),
    do: %{run | pending: nil, decks: Map.update!(run.decks, :relic, &(&1 ++ [relic]))}

  defp resolve(%{pending: %{item: item}} = run, :buy_item) do
    actor = State.actor!(run.state, run.owner)
    remaining = actor.gold - Quantity.evaluate(item.price, run.state)
    state = State.put_actor(run.state, run.owner, %{actor | gold: remaining})
    run = %{run | state: state, pending: nil}

    case item do
      %Potion{} = potion ->
        case PotionInventory.gain(run.state, run.owner, potion) do
          {:ok, state} -> %{run | state: state}
          {:full, state} -> %{run | state: PotionInventory.put_offer(state, run.owner, potion)}
        end

      %Relic{} = relic ->
        acquire_relic(run, relic, :relic)
    end
  end

  defp resolve(run, {:use_potion, index}) do
    {state, _} = PotionInventory.use(run.state, run.owner, index, :execute, catalog: run.catalog)
    %{run | state: state}
  end

  defp resolve(run, {tag, _} = action)
       when tag in [:claim_potion_offer, :skip_potion_offer, :discard_potion] do
    {state, _} = PotionInventory.resolve_reward(run.state, run.owner, action)
    %{run | state: state}
  end

  defp resolve(run, {:choose_run_cards, copies}) do
    callback =
      case run.pending.op do
        :remove_cards -> &remove/2
        :upgrade_cards -> &upgrade/2
        :transform_cards -> &transform/2
      end

    Enum.reduce(copies, %{run | pending: nil}, &callback.(&2, &1))
  end

  defp resolve(%{pending: %{kind: :gold, amount: amount}} = run, :claim_gold),
    do: apply_rule(%{run | pending: nil}, Effect.gain_gold(run.owner, amount))

  defp resolve(run, :claim_gold) do
    amount = Quantity.literal(:gold, run.encounter_gold)
    apply_rule(%{run | encounter_gold: 0}, Effect.gain_gold(run.owner, amount))
  end

  defp resolve(run, :skip_encounter_gold), do: %{run | encounter_gold: 0}

  defp resolve(run, {:reveal_encounter_reward, kind}) do
    run = resolve(run, {:skip_encounter_reward, kind})
    apply_rule(run, EncounterReward.reveal_rule(kind, run.owner))
  end

  defp resolve(run, {:skip_encounter_reward, kind}),
    do: %{run | encounter_items: List.delete(run.encounter_items, kind)}

  defp resolve(%{pending: %{kind: :gold}} = run, :skip_run_reward), do: %{run | pending: nil}

  defp resolve(run, {:jump_room, room}),
    do: %{run | pending: nil, room_jump: room}

  defp resolve(run, :skip_run_reward), do: close_pack(run, nil)
  defp resolve(run, {:claim_run_reward, index}), do: close_pack(run, index)

  defp reveal_relic_purchase(run, 0), do: run

  defp reveal_relic_purchase(run, count) do
    {[relic], run} = take(run, :relic, 1)

    if redraw_for_purchase?(relic) do
      run = %{run | decks: Map.update!(run.decks, :relic, &(&1 ++ [relic]))}
      reveal_relic_purchase(run, count - 1)
    else
      %{run | pending: %{kind: :purchase, item: relic}}
    end
  end

  defp close_pack(%{pending: offer} = run, index) do
    selected = if not is_nil(index), do: Enum.fetch!(offer.cards, index)
    copies = Enum.zip(offer.sources, offer.cards)
    skipped = if is_nil(index), do: copies, else: List.delete_at(copies, index)

    run = return_reward_cards(%{run | pending: nil}, skipped)

    run = continue_card_packs(run, offer.kind, offer.packs)

    case selected do
      %Relic{} = relic ->
        acquire_relic(run, relic, Enum.fetch!(offer.sources, index))

      %Card{} = card ->
        card =
          if Map.get(offer, :upgraded, false) and card.upgrade,
            do: Card.upgraded(card),
            else: card

        run
        |> add_card(card)
        |> grant_foreign_card_board(card, Enum.fetch!(offer.sources, index))

      nil ->
        run
    end
  end

  defp grant_foreign_card_board(run, card, source) when source in @foreign_deck_kinds do
    key = "BGPrismaticShard"

    if not Map.has_key?(run.relics, key) and
         Enum.any?(
           [card.body, card.intrinsic, card.on_draw, card.on_scry_discard],
           &uses_foreign_board?/1
         ) do
      acquire_relic(run, Spire.Content.BoardGame.Relics.fetch!(key), nil)
    else
      run
    end
  end

  defp grant_foreign_card_board(run, _card, _source), do: run

  defp uses_foreign_board?(%Spire.StanceChange{stance: stance}), do: stance != :neutral
  defp uses_foreign_board?(%Spire.Orbs{}), do: true
  defp uses_foreign_board?(%Spire.OrbModifier{}), do: true

  defp uses_foreign_board?(%{__struct__: _} = rule),
    do: rule |> Map.from_struct() |> uses_foreign_board?()

  defp uses_foreign_board?(rule) when is_map(rule),
    do: rule |> Map.values() |> uses_foreign_board?()

  defp uses_foreign_board?(rules) when is_list(rules),
    do: Enum.any?(rules, &uses_foreign_board?/1)

  defp uses_foreign_board?(rule) when is_tuple(rule),
    do: rule |> Tuple.to_list() |> uses_foreign_board?()

  defp uses_foreign_board?(_), do: false

  defp selections(_choices, 0), do: [[]]
  defp selections([], _count), do: []

  defp selections([first | rest], count),
    do: Enum.map(selections(rest, count - 1), &[first | &1]) ++ selections(rest, count)

  defp continue_card_packs(run, kind, packs) when packs > 1 do
    op = %{normal: :normal_packs, relic: :relic_offer, boss: :boss_offer}[kind]
    rule = RunItemEffect.new(op, Quantity.literal(:count, packs - 1))
    %{run | queue: [rule | run.queue]}
  end

  defp continue_card_packs(run, _kind, _packs), do: run

  def observe_offer(offer, run \\ nil)

  def observe_offer(nil, _run), do: nil

  def observe_offer(%{cards: cards} = offer, run) do
    %{
      offer
      | cards:
          Enum.map(cards, fn
            %Card{} = card ->
              card |> preview_card(run, Map.get(offer, :upgraded, false)) |> Card.mechanics()

            %Relic{} = relic ->
              Relic.mechanics(relic)
          end)
    }
  end

  def observe_offer(%{kind: :purchase, item: %module{} = item}, _run),
    do: %{kind: :purchase, item: module.mechanics(item)}

  def observe_offer(%{kind: :gold, amount: amount}, _run),
    do: %{kind: :gold, amount: Quantity.mechanics(amount)}

  def observe_offer(offer, _run), do: offer
end
