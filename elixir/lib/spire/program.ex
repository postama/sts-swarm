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

  def run(%State{} = state, rule) do
    rule!(rule)
    {state, reverse_trace} = execute(state, rule, [])
    {state, Enum.reverse(reverse_trace)}
  end

  def preview(%State{} = state, rule) do
    {next, trace} = run(state, rule)
    %{observation: State.observe(next), trace: trace}
  end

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

  defp execute(state, %Effect{} = effect, trace) do
    {state, consequence} = Resolver.resolve(state, effect)
    {state, [consequence | trace]}
  end

  defp execute(state, %__MODULE__{op: :sequence, arguments: rules}, trace) do
    Enum.reduce(rules, {state, trace}, fn rule, {state, trace} -> execute(state, rule, trace) end)
  end

  defp execute(state, %__MODULE__{op: :conditional, arguments: [condition, yes, no]}, trace) do
    execute(state, if(Condition.evaluate(condition, state), do: yes, else: no), trace)
  end

  defp execute(state, %__MODULE__{op: :repeat, arguments: [count, body]}, trace) do
    case Quantity.evaluate(count, state) do
      0 ->
        {state, trace}

      count when is_integer(count) and count > 0 ->
        Enum.reduce(1..count, {state, trace}, fn _, {state, trace} ->
          execute(state, body, trace)
        end)
    end
  end

  defp rule!(%Effect{}), do: :ok
  defp rule!(%__MODULE__{}), do: :ok
  defp rule!(_), do: raise(ArgumentError, "expected a typed effect or program")
end
