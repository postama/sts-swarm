defmodule Spire.HpLossGuard do
  @moduledoc "Finite HP-loss prevention held by an individual physical Power card."
  alias Spire.{CardMove, CardRef, Quantity, State, Target}

  @enforce_keys [:owner, :card, :count]
  defstruct [:owner, :card, :count]
  @type t :: %__MODULE__{}

  def new(owner, card, %Quantity{unit: :count} = count) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid HP-loss guard source")

    %__MODULE__{owner: owner, card: card, count: count}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        CardRef.bind(rule.card, bindings),
        Quantity.bind_targets(rule.count, bindings)
      )

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule),
    do: %{
      op: :guard_hp_loss,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      count: Quantity.mechanics(rule.count),
      scope: :any_hp_loss,
      on_depletion: :exhaust_source
    }

  def install(state, rule, catalog) do
    zones = State.zones!(state, rule.owner)
    guards = Map.get(state.hp_loss_guards, rule.owner, [])
    remaining = Quantity.evaluate(rule.count, state, catalog)

    unless State.actor!(state, rule.owner).role == :player and
             rule.card in zones.playing and remaining > 0 and
             Enum.all?(guards, &(&1.card != rule.card)),
           do: raise(ArgumentError, "HP-loss guard requires a unique playing Power")

    guard = %{card: rule.card, remaining: remaining}

    {put_guards(state, rule.owner, guards ++ [guard]),
     Map.put(mechanics(rule), :remaining, remaining)}
  end

  def prevent(state, _owner, 0), do: {state, nil}

  def prevent(state, owner, loss) do
    case Map.get(state.hp_loss_guards, owner, []) do
      [] ->
        {state, nil}

      [%{remaining: 1} = guard | rest] ->
        state = put_guards(state, owner, rest)
        zones = State.zones!(state, owner)
        from = if guard.card in zones.playing, do: :playing, else: :powers

        {next, movement} =
          CardMove.resolve(state, CardMove.new(owner, guard.card, from, :exhaust))

        {next, %{card: guard.card, prevented: loss, remaining: 0, movement: movement}}

      [guard | rest] ->
        guard = %{guard | remaining: guard.remaining - 1}
        {put_guards(state, owner, [guard | rest]), Map.put(guard, :prevented, loss)}
    end
  end

  def prune(state, owner, zones) do
    guards =
      Enum.filter(
        Map.get(state.hp_loss_guards, owner, []),
        &(&1.card in zones.powers or &1.card in zones.playing)
      )

    put_guards(state, owner, guards)
  end

  def validate_state!(state) do
    Enum.each(state.hp_loss_guards, fn {owner, guards} ->
      zones = State.zones!(state, owner)

      unless State.actor!(state, owner).role == :player and is_list(guards) and guards != [] and
               Enum.all?(guards, fn guard ->
                 is_integer(guard.remaining) and guard.remaining > 0 and
                   (guard.card in zones.playing or guard.card in zones.powers)
               end) and length(Enum.uniq_by(guards, & &1.card)) == length(guards),
             do: raise(ArgumentError, "invalid physical HP-loss guards")
    end)

    state
  end

  defp put_guards(state, owner, []),
    do: %{state | hp_loss_guards: Map.delete(state.hp_loss_guards, owner)}

  defp put_guards(state, owner, guards),
    do: %{state | hp_loss_guards: Map.put(state.hp_loss_guards, owner, guards)}
end
