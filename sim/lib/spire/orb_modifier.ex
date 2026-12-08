defmodule Spire.OrbModifier do
  @moduledoc "Typed changes to an Orb's passive or Evoke magnitude and damage targeting."
  alias Spire.{Orbs, Quantity}

  @enforce_keys [:orb, :timing, :op, :amount]
  defstruct [:orb, :timing, :op, :amount]

  def bonus(orb, timing, %Quantity{unit: :count} = amount) do
    unless orb in [:all | Orbs.types()] and timing in [:passive, :evoke],
      do: raise(ArgumentError, "invalid Orb bonus scope")

    _ =
      amount
      |> Quantity.bind_targets(%{self: "owner"})
      |> Quantity.bind_context(%{power_stacks: 1})

    %__MODULE__{orb: orb, timing: timing, op: :bonus, amount: amount}
  end

  def chosen_row(orb) when orb in [:lightning, :dark],
    do: %__MODULE__{orb: orb, timing: :both, op: :chosen_row, amount: nil}

  def mechanics(modifier),
    do: %{
      orb: modifier.orb,
      timing: modifier.timing,
      op: modifier.op,
      amount: if(modifier.amount, do: Quantity.mechanics(modifier.amount))
    }

  def applicable(state, owner, orb, timing) do
    for {_key, entry} <- Map.get(state.powers, owner, %{}),
        entry.stacks > 0,
        modifier <- entry.definition.orb_modifiers,
        modifier.orb in [:all, orb],
        modifier.timing in [:both, timing],
        do: {modifier, entry.stacks}
  end

  def amount(modifiers, unit, owner) do
    modifiers
    |> Enum.flat_map(fn
      {%{op: :bonus, amount: amount}, stacks} ->
        [
          amount
          |> Quantity.bind_targets(%{self: owner})
          |> Quantity.bind_context(%{power_stacks: stacks})
          |> then(&Quantity.as(unit, &1))
        ]

      _ ->
        []
    end)
  end

  def row?(modifiers), do: Enum.any?(modifiers, &match?({%{op: :chosen_row}, _}, &1))
end
