defmodule Spire.Condition do
  @moduledoc "Typed predicates over resource expressions; preserved in model input."
  alias Spire.{CardRef, Quantity, State, Target}
  @comparisons [:eq, :lt, :lte, :gt, :gte]
  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]
  @type t :: %__MODULE__{op: atom(), arguments: list()}

  @doc "Whether the public shared die has a face, including a tentative roll."
  def die_rolled, do: %__MODULE__{op: :die_rolled, arguments: []}

  def actor_flag(actor, :minion = flag, value \\ true) when is_boolean(value) do
    unless Target.valid?(actor), do: raise(ArgumentError, "invalid actor flag target")
    %__MODULE__{op: :actor_flag, arguments: [actor, flag, value]}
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

  def bind(%__MODULE__{op: :actor_flag} = condition, _amount), do: condition
  def bind(%__MODULE__{op: :card_retention_granted} = condition, _amount), do: condition
  def bind(%__MODULE__{op: :card_in} = condition, _amount), do: condition
  def bind(%__MODULE__{op: :stance_is} = condition, _amount), do: condition

  def bind(%__MODULE__{} = condition, amount) do
    arguments =
      Enum.map(condition.arguments, fn
        %__MODULE__{} = nested -> bind(nested, amount)
        %Quantity{} = quantity -> Quantity.bind(quantity, amount)
      end)

    %{condition | arguments: arguments}
  end

  def bind_targets(%__MODULE__{op: :actor_flag, arguments: [actor, flag, value]}, bindings),
    do: actor_flag(Target.bind(actor, bindings), flag, value)

  def bind_targets(%__MODULE__{op: :card_in, arguments: [owner, card, zone]}, bindings),
    do: card_in(Target.bind(owner, bindings), CardRef.bind(card, bindings), zone)

  def bind_targets(%__MODULE__{op: :stance_is, arguments: [owner, stance]}, bindings),
    do: stance_is(Target.bind(owner, bindings), stance)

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

  def bind_play(%__MODULE__{op: :actor_flag} = condition, _context), do: condition
  def bind_play(%__MODULE__{op: :card_in} = condition, _context), do: condition
  def bind_play(%__MODULE__{op: :stance_is} = condition, _context), do: condition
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
    do: condition |> Quantity.bind_counts(state, catalog) |> evaluate(state)

  def evaluate(%__MODULE__{op: :all, arguments: conditions}, state),
    do: Enum.all?(conditions, &evaluate(&1, state))

  def evaluate(%__MODULE__{op: :die_rolled, arguments: []}, %State{die: die}),
    do: die.face in 1..6

  def evaluate(%__MODULE__{op: :actor_flag, arguments: [actor, flag, value]}, state),
    do: Map.fetch!(State.actor!(state, actor), flag) == value

  def evaluate(%__MODULE__{op: :stance_is, arguments: [owner, stance]}, state),
    do: State.stance!(state, owner) == stance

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

  def mechanics(%__MODULE__{op: :actor_flag, arguments: [actor, flag, value]}),
    do: %{op: :actor_flag, actor: Target.mechanics(actor), flag: flag, value: value}

  def mechanics(%__MODULE__{op: :card_in, arguments: [owner, card, zone]}),
    do: %{op: :card_in, owner: Target.mechanics(owner), card: CardRef.mechanics(card), zone: zone}

  def mechanics(%__MODULE__{op: :stance_is, arguments: [owner, stance]}),
    do: %{op: :stance_is, owner: Target.mechanics(owner), stance: stance}

  def mechanics(%__MODULE__{op: op, arguments: arguments}) do
    arguments =
      Enum.map(arguments, fn
        %__MODULE__{} = condition -> mechanics(condition)
        %Quantity{} = quantity -> Quantity.mechanics(quantity)
      end)

    %{op: op, arguments: arguments}
  end
end
