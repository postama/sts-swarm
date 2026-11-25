defmodule Spire.EnemyRegrowth do
  @moduledoc "Revive a defeated member at round start if its enemy group still survives."
  alias Spire.{Power, PowerChange, Quantity, State}

  @enforce_keys [:group, :hp]
  defstruct [:group, :hp]

  def new(group, %Quantity{unit: :hp} = hp) when is_binary(group) and group != "",
    do: %__MODULE__{group: group, hp: hp}

  def mechanics(rule),
    do: %{hp: Quantity.mechanics(rule.hp), condition: :living_same_group, timing: :round_start}

  def reserve(state, %{target: target, defeated: true, before: %{role: :enemy}}) do
    case Enum.find(PowerChange.sources(state, target), fn {_, entry} ->
           entry.stacks > 0 and entry.definition.regrowth
         end) do
      nil -> state
      {_, entry} -> %{state | regrowing: Map.put(state.regrowing, target, entry.definition)}
    end
  end

  def reserve(state, _result), do: state

  def eligible(%{regrowing: queue}) when map_size(queue) == 0, do: []

  def eligible(state) do
    groups =
      for {id, actor} <- state.actors,
          actor.role == :enemy and actor.hp > 0,
          {_, entry} <- PowerChange.sources(state, id),
          entry.stacks > 0,
          rule = entry.definition.regrowth,
          rule,
          into: MapSet.new(),
          do: rule.group

    for {id, power} <- state.regrowing,
        State.actor!(state, id).hp == 0,
        MapSet.member?(groups, power.regrowth.group),
        do: {id, power}
  end

  def restore(state) do
    order = Enum.sort(eligible(state))
    state = %{state | regrowing: %{}}

    Enum.map_reduce(order, state, fn {owner, power}, state ->
      actor = State.actor!(state, owner)
      hp = power.regrowth.hp |> Quantity.bind_targets(%{self: owner}) |> Quantity.evaluate(state)
      hp = min(actor.max_hp, hp)
      unless hp > 0, do: raise(ArgumentError, "regrowth must restore HP")

      state = State.put_actor(state, owner, %{actor | hp: hp})

      {state, _} =
        PowerChange.resolve(
          state,
          PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, 1))
        )

      {%{op: :enemy_regrown, owner: owner, hp: hp}, state}
    end)
  end

  def validate_state!(state) do
    unless is_map(state.regrowing) and
             Enum.all?(state.regrowing, fn {id, power} ->
               match?(%{role: :enemy, hp: 0}, state.actors[id]) and
                 match?(%Power{regrowth: %__MODULE__{}}, power)
             end),
           do: raise(ArgumentError, "invalid regrowth queue")

    state
  end
end
