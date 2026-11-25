defmodule Spire.PotionInventory do
  @moduledoc "Owned potion copies and capacity, independent of the reward deck."
  alias Spire.{DieControl, Potion, Program, Quantity, State}
  defstruct limit: 3, items: []

  def new(items, limit \\ 3) when is_list(items) and limit in [2, 3] do
    unless length(items) <= limit and Enum.all?(items, &is_struct(&1, Potion)),
      do: raise(ArgumentError, "invalid potion inventory")

    %__MODULE__{items: items, limit: limit}
  end

  def for_ascension(items, level) when is_integer(level) and level >= 0,
    do: new(items, if(level >= 4, do: 2, else: 3))

  def validate_state!(state) do
    Enum.each(state.potions, fn {owner, inventory} ->
      unless State.actor!(state, owner).role == :player,
        do: raise(ArgumentError, "only players can own potions")

      _ = new(inventory.items, inventory.limit)
    end)

    Enum.each(state.potion_offers, fn {owner, offers} ->
      unless State.actor!(state, owner).role == :player and is_list(offers) and offers != [] and
               Enum.all?(offers, &is_struct(&1, Potion)),
             do: raise(ArgumentError, "invalid potion reward offers")
    end)

    if state.potion_deck, do: put_deck(state, state.potion_deck), else: state
  end

  def put_deck(state, deck) when is_list(deck) do
    unless Enum.all?(deck, &is_struct(&1, Potion)),
      do: raise(ArgumentError, "invalid potion deck")

    %{state | potion_deck: deck}
  end

  def get(state, owner), do: Map.get(state.potions, owner, %__MODULE__{})

  def put(state, owner, %__MODULE__{} = inventory) do
    unless State.actor!(state, owner).role == :player,
      do: raise(ArgumentError, "only players have potion inventories")

    inventory = new(inventory.items, inventory.limit)
    %{state | potions: Map.put(state.potions, owner, inventory)}
  end

  def gain(state, owner, %Potion{} = potion) do
    inventory = get(state, owner)

    cond do
      Spire.Power.blocks_gain?(state, owner, :potions) -> {:blocked, state}
      length(inventory.items) >= inventory.limit -> {:full, state}
      true -> {:ok, put(state, owner, %{inventory | items: inventory.items ++ [potion]})}
    end
  end

  def discard(state, owner, index) when is_integer(index) and index >= 0 do
    inventory = get(state, owner)
    potion = Enum.fetch!(inventory.items, index)
    state = put(state, owner, %{inventory | items: List.delete_at(inventory.items, index)})
    {recycle(state, potion), potion}
  end

  defp recycle(%{potion_deck: nil} = state, _potion), do: state
  defp recycle(state, potion), do: %{state | potion_deck: state.potion_deck ++ [potion]}

  def reveal_for_purchase(%{potion_deck: [potion | rest]} = state),
    do: {potion, %{state | potion_deck: rest}}

  def reveal_for_purchase(state), do: {nil, state}

  def return_to_deck(state, %Potion{} = potion), do: recycle(state, potion)

  def put_offer(state, owner, %Potion{} = potion) do
    offers = Map.update(state.potion_offers, owner, [potion], &(&1 ++ [potion]))
    %{state | potion_offers: offers}
  end

  def offers(state, owner), do: Map.get(state.potion_offers, owner, [])

  def offerable_count(state, owner, count) do
    unless State.actor!(state, owner).role == :player,
      do: raise(ArgumentError, "only players can receive potion offers")

    if Spire.Power.blocks_gain?(state, owner, :potions),
      do: 0,
      else: min(count, length(state.potion_deck || []))
  end

  def offer(state, _owner, 0), do: {state, %{op: :potions_offered, count: 0}}

  def offer(state, owner, count) do
    {drawn, remaining} = Enum.split(state.potion_deck, count)
    offers = Map.put(state.potion_offers, owner, offers(state, owner) ++ drawn)

    {%{state | potion_deck: remaining, potion_offers: offers},
     %{op: :potions_offered, owner: owner, count: length(drawn)}}
  end

  def reward_actions(state, owner) do
    inventory = get(state, owner)
    offers = offers(state, owner)

    declines = Enum.map(Enum.with_index(offers), fn {_, index} -> {:skip_potion_offer, index} end)

    cond do
      Spire.Power.blocks_gain?(state, owner, :potions) ->
        declines

      length(inventory.items) < inventory.limit ->
        Enum.map(declines, fn {_, index} -> {:claim_potion_offer, index} end) ++ declines

      true ->
        Enum.map(Enum.with_index(inventory.items), fn {_, index} -> {:discard_potion, index} end) ++
          declines
    end
  end

  def resolve_reward(state, owner, {:discard_potion, index}) do
    {state, potion} = discard(state, owner, index)
    {state, %{op: :potion_discarded, owner: owner, potion: potion.key}}
  end

  def resolve_reward(state, owner, {decision, index})
      when decision in [:claim_potion_offer, :skip_potion_offer] do
    offers = offers(state, owner)
    potion = Enum.fetch!(offers, index)
    remaining = List.delete_at(offers, index)

    offers =
      if remaining == [],
        do: Map.delete(state.potion_offers, owner),
        else: Map.put(state.potion_offers, owner, remaining)

    state = %{state | potion_offers: offers}

    state =
      if decision == :claim_potion_offer do
        {:ok, next} = gain(state, owner, potion)
        next
      else
        recycle(state, potion)
      end

    {state, %{op: decision, owner: owner, potion: potion.key}}
  end

  def available(state, owner, timing \\ :combat) do
    state
    |> get(owner)
    |> Map.fetch!(:items)
    |> Enum.with_index()
    |> Enum.flat_map(fn {potion, index} ->
      if not is_nil(potion.body) and (timing == :combat or potion.outside_combat),
        do: [{:use_potion, index}],
        else: []
    end)
  end

  def register_die_controls(state, owner) do
    Enum.reduce(die_controls(state, owner), state, fn {id, _index, potion}, current ->
      DieControl.register(current, id, potion.die_control)
    end)
  end

  def commit_die_control(state, owner) do
    controls = die_controls(state, owner)
    ids = Enum.map(controls, &elem(&1, 0))

    {state, trace} =
      case Enum.find(controls, fn {id, _, _} -> Map.has_key?(state.die_control_uses, id) end) do
        nil ->
          {state, []}

        {_, index, potion} ->
          {state, _} = discard(state, owner, index)
          {state, [use_marker(owner, index, potion)]}
      end

    {%{
       state
       | die_controls: Map.drop(state.die_controls, ids),
         die_control_uses: Map.drop(state.die_control_uses, ids)
     }, trace}
  end

  defp die_controls(state, owner) do
    state
    |> get(owner)
    |> Map.fetch!(:items)
    |> Enum.with_index()
    |> Enum.flat_map(fn {potion, index} ->
      if potion.die_control,
        do: [{"@potion-die/" <> Integer.to_string(index), index, potion}],
        else: []
    end)
  end

  def use(state, owner, index, mode, options) do
    {state, potion} = discard(state, owner, index)
    rule = Potion.bind(potion, owner)
    marker = use_marker(owner, index, potion)

    case mode do
      :execute ->
        {next, trace} = Program.run(state, rule, options)
        {next, [marker | trace]}

      :preview ->
        case Program.preview_transition(state, rule, options) do
          {next, trace} -> {next, [marker | trace]}
          {:chance, next, trace, blocked} -> {:chance, next, [marker | trace], blocked}
        end
    end
  end

  defp use_marker(owner, index, potion),
    do: %{op: :potion_used, owner: owner, index: index, potion: potion.key}

  def revive(state, owner) do
    case Enum.find_index(get(state, owner).items, & &1.lethal_revival) do
      nil ->
        {state, nil}

      index ->
        {next, potion} = discard(state, owner, index)
        maximum = State.actor!(state, owner).max_hp
        hp = Quantity.evaluate(potion.lethal_revival, state)
        {next, %{source: potion.key, restored_hp: min(hp, maximum)}}
    end
  end

  def observe(state) do
    Map.new(state.potions, fn {owner, inventory} ->
      {owner,
       %{
         limit: Quantity.mechanics(Quantity.literal(:count, inventory.limit)),
         items: Enum.map(inventory.items, &Potion.mechanics/1)
       }}
    end)
  end
end
