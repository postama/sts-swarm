defmodule Spire.Condition do
  @moduledoc "Typed predicates over resource expressions; preserved in model input."
  alias Spire.{CardRef, EnemySelection, Quantity, State, Target}
  @comparisons [:eq, :lt, :lte, :gt, :gte]
  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]
  @type t :: %__MODULE__{op: atom(), arguments: list()}

  @doc "Whether the public shared die has a face, including a tentative roll."
  def die_rolled, do: %__MODULE__{op: :die_rolled, arguments: []}

  def defeated_ally(%EnemySelection{scope: :ally_in_row} = selection),
    do: %__MODULE__{op: :defeated_ally, arguments: [selection]}

  def history_match(owner, %Quantity{unit: :energy} = cost, current_card \\ nil) do
    unless Target.valid?(owner) and (is_nil(current_card) or CardRef.valid?(current_card)),
      do: raise(ArgumentError, "invalid history matcher")

    %__MODULE__{op: :history_match, arguments: [owner, cost, current_card]}
  end

  def stance_is(owner, stance) do
    unless Target.valid?(owner) and stance in Spire.Stance.values(),
      do: raise(ArgumentError, "invalid stance predicate")

    %__MODULE__{op: :stance_is, arguments: [owner, stance]}
  end

  def compare(op, %Quantity{unit: unit} = left, %Quantity{unit: unit} = right)
      when op in @comparisons,
      do: %__MODULE__{op: op, arguments: [left, right]}

  def all(conditions) when is_list(conditions) do
    true = Enum.all?(conditions, &is_struct(&1, __MODULE__))
    %__MODULE__{op: :all, arguments: conditions}
  end

  def any(conditions) when is_list(conditions) do
    true = Enum.all?(conditions, &is_struct(&1, __MODULE__))
    %__MODULE__{op: :any, arguments: conditions}
  end

  def negate(%__MODULE__{} = condition), do: %__MODULE__{op: :not, arguments: [condition]}

  def card_in(owner, card, zone)
      when zone in [:hand, :discard, :exhaust, :playing, :powers, :scry] do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid card-location predicate")

    %__MODULE__{op: :card_in, arguments: [owner, card, zone]}
  end

  def card_in(_owner, _card, _zone),
    do: raise(ArgumentError, "card-location predicates require a public zone")

  def card_retention_granted(owner, card) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid card Retain predicate")

    %__MODULE__{op: :card_retention_granted, arguments: [owner, card]}
  end

  def bind(%__MODULE__{op: :card_retention_granted} = condition, _amount), do: condition
  def bind(%__MODULE__{op: :card_in} = condition, _amount), do: condition
  def bind(%__MODULE__{op: :stance_is} = condition, _amount), do: condition
  def bind(%__MODULE__{op: :defeated_ally} = condition, _amount), do: condition

  def bind(%__MODULE__{op: :history_match, arguments: [owner, cost, card]}, amount),
    do: history_match(owner, Quantity.bind(cost, amount), card)

  def bind(%__MODULE__{} = condition, amount) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind(nested, amount)
        %Quantity{} = quantity -> Quantity.bind(quantity, amount)
      end)

    %{condition | arguments: arguments}
  end

  def bind_targets(%__MODULE__{op: :card_in, arguments: [owner, card, zone]}, bindings),
    do: card_in(Target.bind(owner, bindings), CardRef.bind(card, bindings), zone)

  def bind_targets(%__MODULE__{op: :stance_is, arguments: [owner, stance]}, bindings),
    do: stance_is(Target.bind(owner, bindings), stance)

  def bind_targets(%__MODULE__{op: :defeated_ally, arguments: [selection]}, bindings),
    do: defeated_ally(EnemySelection.bind_targets(selection, bindings))

  def bind_targets(%__MODULE__{op: :history_match, arguments: [owner, cost, card]}, bindings),
    do:
      history_match(
        Target.bind(owner, bindings),
        Quantity.bind_targets(cost, bindings),
        if(card, do: CardRef.bind(card, bindings), else: nil)
      )

  def bind_targets(%__MODULE__{op: :card_retention_granted, arguments: [owner, card]}, bindings),
    do: card_retention_granted(Target.bind(owner, bindings), CardRef.bind(card, bindings))

  def bind_targets(%__MODULE__{} = condition, bindings) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind_targets(nested, bindings)
        %Quantity{} = quantity -> Quantity.bind_targets(quantity, bindings)
      end)

    %{condition | arguments: arguments}
  end

  def bind_context(condition, context), do: bind_play(condition, context)

  def bind_play(%__MODULE__{op: :card_in} = condition, _context), do: condition
  def bind_play(%__MODULE__{op: :stance_is} = condition, _context), do: condition
  def bind_play(%__MODULE__{op: :defeated_ally} = condition, _context), do: condition

  def bind_play(%__MODULE__{op: :history_match, arguments: [owner, cost, card]}, context),
    do: history_match(owner, Quantity.bind_play(cost, context), card)

  def bind_play(%__MODULE__{op: :card_retention_granted} = condition, _context), do: condition

  def bind_play(%__MODULE__{} = condition, context) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind_play(nested, context)
        %Quantity{} = quantity -> Quantity.bind_play(quantity, context)
      end)

    %{condition | arguments: arguments}
  end

  def evaluate(condition, state, catalog),
    do:
      condition
      |> bind_history(state, catalog)
      |> Quantity.bind_counts(state, catalog)
      |> evaluate(state)

  defp bind_history(
         %__MODULE__{op: :history_match, arguments: [owner, cost, card]},
         state,
         catalog
       ) do
    projected =
      if card do
        definition = Spire.Catalog.card!(catalog, state, card)
        {projected, _} = Spire.PowerChange.consume_card_play(state, owner, definition)
        {projected, _} = Spire.PowerChange.consume_card_rules(projected, owner, definition)
        zones = State.zones!(projected, owner)

        if card in zones.hand do
          zones = Spire.Zones.remove_hand(zones, card)
          State.put_zones(projected, owner, %{zones | playing: zones.playing ++ [card]})
        else
          projected
        end
      else
        state
      end

    match =
      Spire.CardHistory.last_match(
        projected,
        owner,
        Quantity.evaluate(cost, state, catalog),
        catalog
      )

    if is_nil(match), do: any([]), else: all([])
  end

  defp bind_history(%__MODULE__{} = condition, state, catalog),
    do: %{
      condition
      | arguments:
          Enum.map(condition.arguments, fn
            %__MODULE__{} = nested -> bind_history(nested, state, catalog)
            value -> value
          end)
    }

  def evaluate(%__MODULE__{op: :all, arguments: conditions}, state),
    do: Enum.all?(conditions, &evaluate(&1, state))

  def evaluate(%__MODULE__{op: :die_rolled, arguments: []}, %State{die: die}),
    do: die.face in 1..6

  def evaluate(%__MODULE__{op: :history_match} = condition, state),
    do: condition |> bind_history(state, nil) |> evaluate(state)

  def evaluate(%__MODULE__{op: :stance_is, arguments: [owner, stance]}, state),
    do: State.stance!(state, owner) == stance

  def evaluate(%__MODULE__{op: :defeated_ally, arguments: [selection]}, state),
    do: EnemySelection.defeated_ally?(state, selection)

  def evaluate(%__MODULE__{op: :any, arguments: conditions}, state),
    do: Enum.any?(conditions, &evaluate(&1, state))

  def evaluate(%__MODULE__{op: :not, arguments: [condition]}, state),
    do: not evaluate(condition, state)

  def evaluate(%__MODULE__{op: op, arguments: [left, right]}, state) when op in @comparisons do
    left = Quantity.evaluate(left, state)
    right = Quantity.evaluate(right, state)

    case op do
      :eq -> left == right
      :lt -> left < right
      :lte -> left <= right
      :gt -> left > right
      :gte -> left >= right
    end
  end

  def evaluate(%__MODULE__{op: :card_in, arguments: [owner, card, zone]}, state),
    do: card in Map.fetch!(State.zones!(state, owner), zone)

  def evaluate(%__MODULE__{op: :card_retention_granted, arguments: [owner, card]}, state),
    do: card in State.zones!(state, owner).retain_grants

  def mechanics(%__MODULE__{op: :card_retention_granted, arguments: [owner, card]}),
    do: %{
      op: :card_retention_granted,
      owner: Target.mechanics(owner),
      card: CardRef.mechanics(card)
    }

  def mechanics(%__MODULE__{op: :history_match, arguments: [owner, cost, card]}),
    do: %{
      op: :history_match,
      owner: Target.mechanics(owner),
      cost: Quantity.mechanics(cost),
      current_card: if(card, do: CardRef.mechanics(card), else: nil),
      scope: :any_player_this_turn,
      cost_rules: :copying_player_current_cost
    }

  def mechanics(%__MODULE__{op: :card_in, arguments: [owner, card, zone]}),
    do: %{op: :card_in, owner: Target.mechanics(owner), card: CardRef.mechanics(card), zone: zone}

  def mechanics(%__MODULE__{op: :stance_is, arguments: [owner, stance]}),
    do: %{op: :stance_is, owner: Target.mechanics(owner), stance: stance}

  def mechanics(%__MODULE__{op: :defeated_ally, arguments: [selection]}),
    do: %{op: :defeated_ally, selection: EnemySelection.mechanics(selection)}

  def mechanics(%__MODULE__{op: op, arguments: arguments}) do
    arguments =
      Enum.map(arguments, fn
        %__MODULE__{} = condition -> mechanics(condition)
        %Quantity{} = quantity -> Quantity.mechanics(quantity)
      end)

    %{op: op, arguments: arguments}
  end
end
