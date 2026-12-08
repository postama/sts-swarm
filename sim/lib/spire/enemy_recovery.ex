defmodule Spire.EnemyRecovery do
  @moduledoc "A one-use recovery at zero HP with optional immediate scripted intent change."
  alias Spire.{Effect, Event, PowerChange, Quantity, Reactions, State, Status}

  @enforce_keys [:heal]
  defstruct [:heal, :next_index, :strength, clear: []]

  def new(%Quantity{unit: :hp} = heal, options \\ []) do
    rule = struct!(__MODULE__, Keyword.put(options, :heal, heal))

    unless (is_nil(rule.next_index) or (is_integer(rule.next_index) and rule.next_index >= 0)) and
             (is_nil(rule.strength) or match?(%Quantity{unit: :strength}, rule.strength)) and
             Enum.sort(Enum.uniq(rule.clear)) == rule.clear and
             Enum.all?(rule.clear, &(&1 in [:weak, :vulnerable])) do
      raise ArgumentError, "invalid enemy recovery"
    end

    rule
  end

  def mechanics(rule) do
    %{
      heal: Quantity.mechanics(rule.heal),
      next_index: rule.next_index,
      strength: if(rule.strength, do: Quantity.mechanics(rule.strength)),
      clear: rule.clear
    }
  end

  def attempt(state, owner, at_zero) do
    sources = PowerChange.sources(state, owner)

    case Enum.find(sources, fn {_, entry} ->
           entry.stacks > 0 and entry.definition.enemy_recovery
         end) do
      nil ->
        {state, at_zero, nil}

      {_key, entry} ->
        rule = entry.definition.enemy_recovery

        bind = fn amount ->
          amount |> Quantity.bind_targets(%{self: owner}) |> Quantity.evaluate(state)
        end

        healed = min(at_zero.max_hp, bind.(rule.heal))
        unless healed > 0, do: raise(ArgumentError, "enemy recovery must restore HP")

        remove =
          PowerChange.new(
            :remove_power,
            owner,
            entry.definition,
            Quantity.literal(:count, entry.stacks)
          )

        {state, _} = PowerChange.resolve(state, remove)
        state = State.put_actor(state, owner, %{at_zero | hp: healed})

        {state, strength_gained} =
          if rule.strength do
            amount = Quantity.literal(:strength, bind.(rule.strength))
            {next, result} = Status.resolve(state, Effect.gain_strength(owner, amount))
            {next, result.change}
          else
            {state, 0}
          end

        actor = Enum.reduce(rule.clear, State.actor!(state, owner), &Map.put(&2, &1, 0))
        state = State.put_actor(state, owner, actor)

        state =
          if is_nil(rule.next_index), do: state, else: queue_jump(state, owner, rule.next_index)

        events =
          [Event.new(:healed, owner, Quantity.literal(:hp, healed))] ++
            if strength_gained > 0,
              do: [
                Event.new(:strength_gained, owner, Quantity.literal(:strength, strength_gained))
              ],
              else: []

        {Reactions.record_window(state, events), actor,
         %{restored_hp: healed, strength_gained: strength_gained, cleared: rule.clear}}
    end
  end

  def queue_jump(state, owner, index)
      when is_binary(owner) and is_integer(index) and index >= 0 do
    %{state | enemy_jumps: Map.put(state.enemy_jumps, owner, index)}
  end

  def validate_state!(state) do
    unless is_map(state.enemy_jumps) and
             Enum.all?(state.enemy_jumps, fn {id, index} ->
               match?(%{role: :enemy}, state.actors[id]) and is_integer(index) and index >= 0
             end),
           do: raise(ArgumentError, "invalid enemy intent changes")

    state
  end
end
