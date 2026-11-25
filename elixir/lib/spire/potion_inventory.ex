defmodule Spire.PotionInventory do
  @moduledoc "Owned potion copies and capacity, independent of the reward deck."
  alias Spire.{DieControl, Potion, Program, Quantity, State}
  defstruct limit: 3, items: []

  def new(items, limit \\ 3) when is_list(items) and limit in [2, 3] do
    unless length(items) <= limit and Enum.all?(items, &is_struct(&1, Potion)),
      do: raise(ArgumentError, "invalid potion inventory")

    %__MODULE__{items: items, limit: limit}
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

    if length(inventory.items) < inventory.limit,
      do: {:ok, put(state, owner, %{inventory | items: inventory.items ++ [potion]})},
      else: {:full, state}
  end

  def discard(state, owner, index) when is_integer(index) and index >= 0 do
    inventory = get(state, owner)
    potion = Enum.fetch!(inventory.items, index)
    {put(state, owner, %{inventory | items: List.delete_at(inventory.items, index)}), potion}
  end

  def available(state, owner) do
    state
    |> get(owner)
    |> Map.fetch!(:items)
    |> Enum.with_index()
    |> Enum.flat_map(fn {potion, index} ->
      if potion.body, do: [{:use_potion, index}], else: []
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
