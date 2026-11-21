defmodule Spire.PowerChange do
  @moduledoc "Compositional application/removal of a structured Power with exact stack state."
  alias Spire.{Power, Quantity, State, Target}
  @enforce_keys [:op, :owner, :power, :amount]
  defstruct [:op, :owner, :power, :amount]
  @type t :: %__MODULE__{}

  def new(op, owner, %Power{} = power, %Quantity{unit: :count} = amount)
      when op in [:apply_power, :remove_power] do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid Power owner")
    %__MODULE__{op: op, owner: owner, power: power, amount: amount}
  end

  def bind_targets(change, bindings),
    do: %{
      change
      | owner: Target.bind(change.owner, bindings),
        amount: Quantity.bind_targets(change.amount, bindings)
    }

  def mechanics(change),
    do: %{
      op: change.op,
      owner: Target.mechanics(change.owner),
      power: Map.put(Power.mechanics(change.power), :key, change.power.key),
      amount: Quantity.mechanics(change.amount)
    }

  def resolve(%State{} = state, %__MODULE__{} = change) do
    _ = State.actor!(state, change.owner)
    powers = Map.get(state.powers, change.owner, %{})
    current = Map.get(powers, change.power.key)

    if current && current.definition != change.power,
      do: raise(ArgumentError, "Power key already has a different definition")

    before = if current, do: current.stacks, else: 0
    amount = Quantity.evaluate(change.amount, state)

    after_count =
      cond do
        change.op == :remove_power -> max(0, before - amount)
        change.power.replace_stacks_on_apply and amount > 0 -> amount
        true -> before + amount
      end

    after_count =
      if change.op == :apply_power and not is_nil(change.power.max_stacks),
        do: min(change.power.max_stacks, after_count),
        else: after_count

    powers =
      if after_count == 0,
        do: Map.delete(powers, change.power.key),
        else: Map.put(powers, change.power.key, %{definition: change.power, stacks: after_count})

    owners =
      if map_size(powers) == 0,
        do: Map.delete(state.powers, change.owner),
        else: Map.put(state.powers, change.owner, powers)

    state = %{state | powers: owners}
    prefix = prefix(change.owner, change.power.key)

    triggers =
      state.reactions.triggers
      |> Enum.reject(fn {id, _} -> String.starts_with?(id, prefix) end)
      |> Map.new()

    triggers =
      if after_count == 0,
        do: triggers,
        else:
          change.power.triggers
          |> Enum.with_index()
          |> Enum.reduce(triggers, fn {trigger, index}, acc ->
            Map.put(
              acc,
              prefix <> Integer.to_string(index),
              Power.bind(trigger, change.owner, after_count)
            )
          end)

    state = %{state | reactions: %{state.reactions | triggers: triggers}}

    {state,
     %{
       op: change.op,
       owner: change.owner,
       power: Power.mechanics(change.power),
       amount: amount,
       before_stacks: before,
       after_stacks: after_count,
       stack_change: after_count - before
     }}
  end

  def expiring_after_end_turn?(state, owner),
    do:
      Enum.any?(Map.get(state.powers, owner, %{}), fn {_key, entry} ->
        entry.definition.expires_after_end_turn
      end)

  @doc "Expires owner-bound Powers after end-turn abilities, before discard and enemy actions."
  def expire_after_end_turn(state, owner) do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.sort()
    |> Enum.filter(fn {_key, entry} -> entry.definition.expires_after_end_turn end)
    |> Enum.reduce({state, []}, fn {_key, entry}, {state, trace} ->
      {next, result} =
        resolve(
          state,
          new(:remove_power, owner, entry.definition, Quantity.literal(:count, entry.stacks))
        )

      {next, trace ++ [Map.put(result, :reason, :end_turn_expiry)]}
    end)
  end

  defp prefix(owner, key),
    do:
      "@power/" <>
        Base.url_encode64(owner, padding: false) <>
        "/" <>
        Base.url_encode64(key, padding: false) <> "/"

  def validate_state!(%State{} = state) do
    Enum.each(state.powers, fn {owner, powers} ->
      _ = State.actor!(state, owner)

      Enum.each(powers, fn {key, entry} ->
        _ =
          Power.new(entry.definition.key, entry.definition.triggers,
            max_stacks: entry.definition.max_stacks,
            hit_bonuses: entry.definition.hit_bonuses,
            replace_stacks_on_apply: entry.definition.replace_stacks_on_apply,
            blocks_card_play: entry.definition.blocks_card_play,
            expires_after_end_turn: entry.definition.expires_after_end_turn
          )

        unless entry.definition.key == key and is_integer(entry.stacks) and entry.stacks > 0 and
                 (is_nil(entry.definition.max_stacks) or
                    entry.stacks <= entry.definition.max_stacks),
               do: raise(ArgumentError, "invalid Power instance")
      end)
    end)

    expected =
      for {owner, powers} <- state.powers,
          {key, entry} <- powers,
          {trigger, index} <- Enum.with_index(entry.definition.triggers),
          into: %{},
          do:
            {prefix(owner, key) <> Integer.to_string(index),
             Power.bind(trigger, owner, entry.stacks)}

    actual =
      state.reactions.triggers
      |> Enum.filter(fn {id, _} -> String.starts_with?(id, "@power/") end)
      |> Map.new()

    unless actual == expected,
      do: raise(ArgumentError, "Power stacks and installed abilities disagree")

    state
  end
end
