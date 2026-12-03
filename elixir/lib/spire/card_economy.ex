defmodule Spire.CardEconomy do
  @moduledoc "Card movement and Energy rules that read the current cost of a physical copy."
  alias Spire.{CardCost, CardMove, CardRef, Catalog, Effect, Program, Quantity, State, Target}

  @enforce_keys [:op, :owner]
  defstruct [:op, :owner, :cost, :card, :body, :otherwise]

  @type t :: %__MODULE__{}

  def on_top_cost(owner, cost, body, otherwise \\ Program.sequence([])),
    do: new(:on_discard_top_cost, owner, cost: cost, body: body, otherwise: otherwise)

  def recover_cost(owner, cost), do: new(:recover_discard_cost, owner, cost: cost)

  def recycle(owner, card), do: new(:exhaust_for_energy, owner, card: card)

  def new(op, owner, options) do
    rule = struct!(__MODULE__, Keyword.merge(options, op: op, owner: owner))
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid card cost rule owner")

    case rule do
      %{op: :on_discard_top_cost, cost: %Quantity{unit: :energy}, card: nil} ->
        _ = Program.mechanics(rule.body)
        _ = Program.mechanics(rule.otherwise)

      %{
        op: :recover_discard_cost,
        cost: %Quantity{unit: :energy},
        card: nil,
        body: nil,
        otherwise: nil
      } ->
        :ok

      %{op: :exhaust_for_energy, cost: nil, body: nil, otherwise: nil} ->
        unless CardRef.valid?(rule.card), do: raise(ArgumentError, "invalid exhausted card")

      _ ->
        raise ArgumentError, "invalid card cost rule"
    end

    rule
  end

  def bind_targets(rule, bindings) do
    nested = Map.put(bindings, :chosen_card, CardRef.relative(:chosen))

    %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        cost: if(rule.cost, do: Quantity.bind_targets(rule.cost, bindings)),
        card: if(rule.card, do: CardRef.bind(rule.card, bindings)),
        body: if(rule.body, do: Program.bind_targets(rule.body, nested)),
        otherwise: if(rule.otherwise, do: Program.bind_targets(rule.otherwise, bindings))
    }
  end

  def bind(rule, amount),
    do: %{
      rule
      | cost: if(rule.cost, do: Quantity.bind(rule.cost, amount)),
        body: if(rule.body, do: Program.bind(rule.body, amount)),
        otherwise: if(rule.otherwise, do: Program.bind(rule.otherwise, amount))
    }

  def bind_context(rule, context),
    do: %{
      rule
      | cost: if(rule.cost, do: Quantity.bind_context(rule.cost, context)),
        body: if(rule.body, do: Program.bind_context(rule.body, context)),
        otherwise: if(rule.otherwise, do: Program.bind_context(rule.otherwise, context))
    }

  def mechanics(rule),
    do: %{
      op: rule.op,
      owner: Target.mechanics(rule.owner),
      cost: if(rule.cost, do: Quantity.mechanics(rule.cost)),
      card: if(rule.card, do: CardRef.mechanics(rule.card)),
      body: if(rule.body, do: Program.mechanics(rule.body)),
      otherwise: if(rule.otherwise, do: Program.mechanics(rule.otherwise))
    }

  def expand(state, %{op: :on_discard_top_cost} = rule, catalog) do
    target = List.last(State.zones!(state, rule.owner).discard)
    threshold = Quantity.evaluate(rule.cost, state, catalog)

    if target && current_cost(state, rule.owner, target, catalog) == threshold,
      do: Program.bind_targets(rule.body, %{chosen_card: target}),
      else: rule.otherwise
  end

  def expand(state, %{op: :recover_discard_cost} = rule, catalog) do
    threshold = Quantity.evaluate(rule.cost, state, catalog)

    for copy <- State.zones!(state, rule.owner).discard,
        current_cost(state, rule.owner, copy, catalog) == threshold do
      CardMove.new(rule.owner, copy, :discard, :hand)
    end
    |> Program.sequence()
  end

  def expand(state, %{op: :exhaust_for_energy} = rule, catalog) do
    amount =
      case current_cost(state, rule.owner, rule.card, catalog) do
        :x -> Quantity.resource(rule.owner, :energy)
        :unplayable -> Quantity.literal(:energy, 0)
        cost -> Quantity.literal(:energy, cost)
      end

    Program.sequence([
      CardMove.new(rule.owner, rule.card, :hand, :exhaust),
      Effect.gain_energy(rule.owner, amount)
    ])
  end

  @doc "Reads a physical card's current cost, distinguishing X and cards with no Energy cost."
  def current_cost(state, owner, copy, %Catalog{} = catalog) do
    case Catalog.card!(catalog, state, copy) do
      %{playable: false} -> :unplayable
      card -> playable_cost(state, owner, copy, card, catalog)
    end
  end

  defp playable_cost(state, owner, copy, card, catalog) do
    cost =
      card.cost
      |> CardCost.bind_targets(%{self: owner, target: owner, source_card: copy})
      |> CardCost.bind_play(CardCost.play_context(state, owner, copy))

    cost =
      if copy in State.zones!(state, owner).discard,
        do: cost,
        else: CardCost.effective(cost, state, owner, card, copy)

    case cost do
      %CardCost{} -> :x
      %Quantity{} = amount -> Quantity.evaluate(amount, state, catalog)
    end
  end
end
