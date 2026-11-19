defmodule Spire.Program do
  @moduledoc """
  Composes resource effects without introducing a new operation for every combination.
  This is the rule interpreter, not yet the combat phase or legal-action engine.
  """
  alias Spire.{Condition, Effect, Quantity, Resolver, State}
  @enforce_keys [:op, :arguments]
  defstruct [:op, :arguments]
  @type rule :: Effect.t() | t()
  @type t :: %__MODULE__{op: atom(), arguments: list()}

  def sequence(rules) when is_list(rules) do
    Enum.each(rules, &rule!/1)
    %__MODULE__{op: :sequence, arguments: rules}
  end

  def conditional(%Condition{} = condition, yes, no \\ sequence([])) do
    rule!(yes)
    rule!(no)
    %__MODULE__{op: :conditional, arguments: [condition, yes, no]}
  end

  @doc "Count is evaluated once on entry; effect quantities are evaluated on each iteration."
  def repeat(%Quantity{unit: :count} = count, body) do
    rule!(body)
    %__MODULE__{op: :repeat, arguments: [count, body]}
  end

  def run(%State{} = state, rule, options \\ []) do
    rule!(rule)
    mode = if Keyword.get(options, :combat, false), do: :combat, else: :execute
    {state, reverse_trace} = execute(state, rule, [], mode)
    {state, Enum.reverse(reverse_trace)}
  end

  def preview(%State{} = state, rule, options \\ []) do
    case preview_transition(state, rule, options) do
      {next, trace} ->
        %{observation: State.observe(next), trace: trace}

      {:chance, next, trace, effect} ->
        %{
          status: :requires_chance,
          observation: State.observe(next),
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  @doc false
  def preview_transition(%State{} = state, rule, options \\ []) do
    rule!(rule)
    mode = if Keyword.get(options, :combat, false), do: :combat_preview, else: :preview

    case execute(state, rule, [], mode) do
      {next, trace} -> {next, Enum.reverse(trace)}
      {:chance, next, trace, effect} -> {:chance, next, Enum.reverse(trace), effect}
    end
  end

  def bind_targets(%Effect{} = effect, bindings), do: Effect.bind_targets(effect, bindings)

  def bind_targets(%__MODULE__{op: :sequence, arguments: rules}, bindings),
    do: sequence(Enum.map(rules, &bind_targets(&1, bindings)))

  def bind_targets(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}, bindings),
    do:
      conditional(
        Condition.bind_targets(condition, bindings),
        bind_targets(yes, bindings),
        bind_targets(no, bindings)
      )

  def bind_targets(%__MODULE__{op: :repeat, arguments: [count, body]}, bindings),
    do: repeat(Quantity.bind_targets(count, bindings), bind_targets(body, bindings))

  def bind(%Effect{} = effect, amount),
    do: %{effect | amount: Quantity.bind(effect.amount, amount)}

  def bind(%__MODULE__{op: :sequence, arguments: rules}, amount),
    do: sequence(Enum.map(rules, &bind(&1, amount)))

  def bind(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}, amount),
    do: conditional(Condition.bind(condition, amount), bind(yes, amount), bind(no, amount))

  def bind(%__MODULE__{op: :repeat, arguments: [count, body]}, amount),
    do: repeat(Quantity.bind(count, amount), bind(body, amount))

  def mechanics(%Effect{} = effect), do: Effect.mechanics(effect)

  def mechanics(%__MODULE__{op: :sequence, arguments: rules}),
    do: %{op: :sequence, effects: Enum.map(rules, &mechanics/1)}

  def mechanics(%__MODULE__{op: :conditional, arguments: [condition, yes, no]}),
    do: %{
      op: :conditional,
      condition: Condition.mechanics(condition),
      yes: mechanics(yes),
      no: mechanics(no)
    }

  def mechanics(%__MODULE__{op: :repeat, arguments: [count, body]}),
    do: %{op: :repeat, count: Quantity.mechanics(count), body: mechanics(body)}

  defp execute(state, rule, trace, mode) do
    if mode in [:combat, :combat_preview] and State.outcome(state) != :ongoing,
      do: {state, trace},
      else: execute_rule(state, rule, trace, mode)
  end

  defp execute_rule(state, %Effect{} = effect, trace, mode) do
    if mode in [:preview, :combat_preview] and Resolver.uncertain?(state, effect) do
      {:chance, state, trace, Effect.mechanics(effect)}
    else
      {state, consequence} = Resolver.resolve(state, effect)
      {state, [consequence | trace]}
    end
  end

  defp execute_rule(state, %__MODULE__{op: :sequence, arguments: rules}, trace, mode) do
    execute_sequence(state, rules, trace, mode)
  end

  defp execute_rule(
         state,
         %__MODULE__{op: :conditional, arguments: [condition, yes, no]},
         trace,
         mode
       ) do
    execute(state, if(Condition.evaluate(condition, state), do: yes, else: no), trace, mode)
  end

  defp execute_rule(state, %__MODULE__{op: :repeat, arguments: [count, body]}, trace, mode) do
    case Quantity.evaluate(count, state) do
      0 ->
        {state, trace}

      count when is_integer(count) and count > 0 ->
        execute_sequence(state, List.duplicate(body, count), trace, mode)
    end
  end

  defp execute_sequence(state, rules, trace, mode) do
    Enum.reduce_while(rules, {state, trace}, fn rule, {state, trace} ->
      case execute(state, rule, trace, mode) do
        {:chance, _, _, _} = boundary -> {:halt, boundary}
        result -> {:cont, result}
      end
    end)
  end

  defp rule!(%Effect{}), do: :ok
  defp rule!(%__MODULE__{}), do: :ok
  defp rule!(_), do: raise(ArgumentError, "expected a typed effect or program")
end
