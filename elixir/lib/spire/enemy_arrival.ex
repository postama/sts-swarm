defmodule Spire.EnemyArrival do
  @moduledoc "Next-round summons reserved at a defeat, keeping combat open until they arrive."
  alias Spire.{PowerChange, Program, Quantity, State, Summon}

  def reserve(state, %{target: target, defeated: true, before: %{role: :enemy}}) do
    {state, rules} =
      for {_key, entry} <- PowerChange.sources(state, target),
          entry.stacks > 0,
          entry.definition.death_arrival != [],
          reduce: {state, []} do
        {current, rules} ->
          power = entry.definition

          remove =
            PowerChange.new(:remove_power, target, power, Quantity.literal(:count, entry.stacks))

          {current, _} = PowerChange.resolve(current, remove)

          {current,
           rules ++ Enum.map(power.death_arrival, &Program.bind_targets(&1, %{self: target}))}
      end

    if rules == [],
      do: state,
      else: %{state | death_arrivals: Map.put(state.death_arrivals, target, rules)}
  end

  def reserve(state, _result), do: state

  def validate_state!(state) do
    unless is_map(state.death_arrivals) and
             Enum.all?(state.death_arrivals, fn {id, rules} ->
               match?(%{role: :enemy, hp: 0}, State.actor!(state, id)) and is_list(rules) and
                 rules != [] and Enum.all?(rules, &match?(%Summon{owner: ^id, limit: nil}, &1))
             end),
           do: raise(ArgumentError, "invalid queued enemy arrival")

    state
  end
end
