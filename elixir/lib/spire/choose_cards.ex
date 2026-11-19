defmodule Spire.ChooseCards do
  @moduledoc "A bounded public-zone choice whose body binds each selected physical copy."
  alias Spire.{CardRef, Program, Quantity, Target}
  @enforce_keys [:owner, :zone, :minimum, :maximum, :body]
  defstruct [:owner, :zone, :minimum, :maximum, :body]
  @type t :: %__MODULE__{}

  def new(owner, zone, %Quantity{unit: :count} = minimum, %Quantity{unit: :count} = maximum, body)
      when zone in [:hand, :discard, :exhaust] do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid choice owner")
    _ = Program.mechanics(body)
    %__MODULE__{owner: owner, zone: zone, minimum: minimum, maximum: maximum, body: body}
  end

  def bind_targets(choice, bindings) do
    %{
      choice
      | owner: Target.bind(choice.owner, bindings),
        minimum: Quantity.bind_targets(choice.minimum, bindings),
        maximum: Quantity.bind_targets(choice.maximum, bindings),
        body:
          Program.bind_targets(
            choice.body,
            Map.put(bindings, :chosen_card, CardRef.relative(:chosen))
          )
    }
  end

  def bind(choice, amount),
    do: %{
      choice
      | minimum: Quantity.bind(choice.minimum, amount),
        maximum: Quantity.bind(choice.maximum, amount),
        body: Program.bind(choice.body, amount)
    }

  def bind_context(choice, context),
    do: %{
      choice
      | minimum: Quantity.bind_context(choice.minimum, context),
        maximum: Quantity.bind_context(choice.maximum, context),
        body: Program.bind_context(choice.body, context)
    }

  def mechanics(choice),
    do: %{
      op: :choose_cards,
      owner: Target.mechanics(choice.owner),
      zone: choice.zone,
      minimum: Quantity.mechanics(choice.minimum),
      maximum: Quantity.mechanics(choice.maximum),
      body: Program.mechanics(choice.body)
    }
end
