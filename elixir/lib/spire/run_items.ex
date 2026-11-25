defmodule Spire.RunItems do
  @moduledoc "Run-facing item hooks with physical rewards and explicit, resumable decisions."
  alias Spire.{Card, CardFilter, Catalog, Effect, PotionInventory, PotionReward, Program}
  alias Spire.{Quantity, Relic, RunItemEffect, State}

  @enforce_keys [:state, :owner, :catalog, :deck]
  defstruct [
    :state,
    :owner,
    :catalog,
    :deck,
    :pending,
    :room_jump,
    bottled: [],
    relics: %{},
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

    run
  end

  def equip(run, %Relic{} = relic) do
    ready!(run)
    run |> acquire_relic(relic) |> advance()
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

  def dispatch(run, event) when event in [:rest, :event_entered] do
    ready!(run)
    effects = Enum.flat_map(run.order, fn key -> hooks(run.relics[key].relic, event) end)
    advance(%{run | queue: effects})
  end

  def activate(run, key) do
    ready!(run)
    %{relic: relic} = Map.fetch!(run.relics, key)
    rules = hooks(relic, :manual)
    if rules == [], do: raise(ArgumentError, "relic has no manual run action")
    run = if relic.consume_on == :manual, do: forget(run, key), else: run
    advance(%{run | queue: rules})
  end

  def pay_relic(run, key) do
    ready!(run)
    %{relic: relic, charges: charges} = Map.fetch!(run.relics, key)

    unless relic.payment and (is_nil(charges) or charges > 0),
      do: raise(ArgumentError, "relic cannot be used as payment")

    forget(run, key)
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
  def room_targets(run, targets) when is_list(targets),
    do: %{run | room_targets: Enum.uniq(targets)}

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
          %{definition: Relic.mechanics(entry.relic), charges: entry.charges}
        end),
      deck: Enum.map(run.deck, &{&1, Card.mechanics(Catalog.card!(run.catalog, run.state, &1))}),
      bottled: run.bottled,
      deck_counts: Map.new(run.decks, fn {kind, deck} -> {kind, length(deck)} end),
      pending: observe_offer(run.pending),
      legal_actions: legal_actions(run)
    }
  end

  def legal_actions(%{pending: nil} = run) do
    if PotionInventory.offers(run.state, run.owner) == [] do
      []
    else
      PotionInventory.reward_actions(run.state, run.owner) ++
        PotionInventory.available(run.state, run.owner, :outside_combat)
    end
  end

  def legal_actions(%{pending: %{kind: :cards, candidates: cards, minimum: low, maximum: high}}),
    do: Enum.flat_map(low..high, &selections(cards, &1)) |> Enum.map(&{:choose_run_cards, &1})

  def legal_actions(%{pending: %{kind: kind, cards: cards, minimum: minimum}})
      when kind in [:normal, :rare, :relic] do
    actions = cards |> Enum.with_index() |> Enum.map(fn {_, i} -> {:claim_run_reward, i} end)
    if minimum == 0, do: actions ++ [:skip_run_reward], else: actions
  end

  def legal_actions(%{pending: %{kind: :gold}}), do: [:claim_gold, :skip_run_reward]

  def legal_actions(%{pending: %{kind: :rooms, targets: rooms}}),
    do: Enum.map(rooms, &{:jump_room, &1})

  def step(run, action) do
    unless action in legal_actions(run), do: raise(ArgumentError, "illegal item reward action")
    run |> resolve(action) |> advance()
  end

  def obtain_card(run, %Card{} = card) do
    ready!(run)
    add_card(run, card)
  end

  defp acquire_relic(run, relic) do
    cond do
      relic.inventory_marker ->
        run

      Map.has_key?(run.relics, relic.key) ->
        raise ArgumentError, "relic already owned"

      true ->
        rules = hooks(relic, :equip) ++ hooks(relic, :after_relic_offers)
        charges = if relic.charges, do: Quantity.evaluate(relic.charges, run.state)
        run = %{run | queue: rules ++ run.queue}

        if relic.consume_on == :equip do
          run
        else
          state = Relic.install(run.state, run.owner, relic)
          entry = %{relic: relic, charges: charges}

          %{
            run
            | state: state,
              relics: Map.put(run.relics, relic.key, entry),
              order: run.order ++ [relic.key]
          }
        end
    end
  end

  defp forget(run, key) do
    state = Relic.uninstall(run.state, run.owner, key)
    %{run | state: state, relics: Map.delete(run.relics, key), order: List.delete(run.order, key)}
  end

  defp hooks(relic, event),
    do: for(hook <- relic.run_hooks, hook.event == event, effect <- hook.effects, do: effect)

  defp ready!(%{pending: nil, queue: []} = run) do
    unless PotionInventory.offers(run.state, run.owner) == [],
      do: raise(ArgumentError, "resolve pending potion rewards first")
  end

  defp ready!(_run), do: raise(ArgumentError, "resolve pending item decisions first")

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
    if packs == 0, do: run, else: offer_pack(run, :normal, packs, 3, rule.minimum)
  end

  defp apply_rule(run, %RunItemEffect{op: :rare_offer} = rule),
    do: offer_pack(run, :rare, 1, Quantity.evaluate(rule.amount, run.state), rule.minimum)

  defp apply_rule(run, %RunItemEffect{op: :relic_offer} = rule),
    do: offer_pack(run, :relic, Quantity.evaluate(rule.amount, run.state), 1, rule.minimum)

  defp apply_rule(run, %RunItemEffect{op: :gold_offer, amount: amount}),
    do: %{run | pending: %{kind: :gold, amount: amount}}

  defp apply_rule(run, %RunItemEffect{op: :jump_rooms}) do
    if run.room_targets == [],
      do: run,
      else: %{run | pending: %{kind: :rooms, targets: run.room_targets}}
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
    key =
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

    if key, do: {spend_charge(run, key), Card.upgraded(card)}, else: {run, card}
  end

  defp spend_charge(run, key) do
    entry = Map.fetch!(run.relics, key)
    remaining = entry.charges - 1

    if remaining == 0 and entry.relic.consume_on == :depletion,
      do: forget(run, key),
      else: put_in(run.relics[key].charges, remaining)
  end

  defp upgrade(run, copy) do
    if Map.has_key?(run.state.card_instances, copy) do
      card = Card.upgraded(run.state.card_instances[copy])
      put_in(run.state.card_instances[copy], card)
    else
      %{run | catalog: Catalog.upgrade_copy(run.catalog, copy)}
    end
  end

  defp remove(run, copy), do: %{run | deck: List.delete(run.deck, copy)}

  defp transform(run, copy) do
    case take(run, :normal, 1) do
      {[], run} -> run
      {[card], run} -> run |> remove(copy) |> add_card(card)
    end
  end

  defp take(run, kind, amount) do
    {revealed, kept} = Enum.split(Map.get(run.decks, kind, []), amount)
    {revealed, %{run | decks: Map.put(run.decks, kind, kept)}}
  end

  defp offer_pack(run, _kind, 0, _size, _minimum), do: run

  defp offer_pack(run, kind, packs, size, minimum) do
    {revealed, run} = take(run, kind, size)

    if revealed == [],
      do: run,
      else: %{
        run
        | pending: %{
            kind: kind,
            cards: revealed,
            packs: packs,
            size: size,
            minimum: minimum
          }
      }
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

  defp resolve(%{pending: %{kind: :gold}} = run, :skip_run_reward), do: %{run | pending: nil}

  defp resolve(run, {:jump_room, room}),
    do: %{run | pending: nil, room_jump: room}

  defp resolve(run, :skip_run_reward), do: close_pack(run, nil)
  defp resolve(run, {:claim_run_reward, index}), do: close_pack(run, index)

  defp close_pack(%{pending: offer} = run, index) do
    selected = if not is_nil(index), do: Enum.fetch!(offer.cards, index)
    skipped = if is_nil(index), do: offer.cards, else: List.delete_at(offer.cards, index)
    decks = Map.update!(run.decks, offer.kind, &(&1 ++ skipped))
    run = %{run | decks: decks, pending: nil}

    run =
      if offer.packs > 1 do
        rule =
          case offer.kind do
            :normal -> RunItemEffect.new(:normal_packs, Quantity.literal(:count, offer.packs - 1))
            :relic -> RunItemEffect.new(:relic_offer, Quantity.literal(:count, offer.packs - 1))
          end

        %{run | queue: [rule | run.queue]}
      else
        run
      end

    case selected do
      %Relic{} = relic -> acquire_relic(run, relic)
      %Card{} = card -> add_card(run, card)
      nil -> run
    end
  end

  defp selections(_choices, 0), do: [[]]
  defp selections([], _count), do: []

  defp selections([first | rest], count),
    do: Enum.map(selections(rest, count - 1), &[first | &1]) ++ selections(rest, count)

  defp observe_offer(nil), do: nil

  defp observe_offer(%{cards: cards} = offer) do
    %{
      offer
      | cards:
          Enum.map(cards, fn
            %Card{} = card -> Card.mechanics(card)
            %Relic{} = relic -> Relic.mechanics(relic)
          end)
    }
  end

  defp observe_offer(offer), do: offer
end
