defmodule Spire.ChooseOption do
  @moduledoc "A choice among ordered printed rule branches, without playing a separate physical card."
  alias Spire.{Program, Target}
  @enforce_keys [:owner, :options]
  defstruct [:owner, :options]
  @type t :: %__MODULE__{}
  def new(owner, options) do
    unless Target.valid?(owner) and is_list(options) and options != [],
      do: raise(ArgumentError, "option choices require an owner and nonempty rule branches")

    Enum.each(options, &Program.mechanics/1)
    %__MODULE__{owner: owner, options: options}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        Enum.map(rule.options, &Program.bind_targets(&1, bindings))
      )

  def bind(rule, amount), do: new(rule.owner, Enum.map(rule.options, &Program.bind(&1, amount)))

  def bind_context(rule, context),
    do: new(rule.owner, Enum.map(rule.options, &Program.bind_context(&1, context)))

  def mechanics(rule),
    do: %{
      op: :choose_option,
      owner: Target.mechanics(rule.owner),
      options: Enum.map(rule.options, &Program.mechanics/1)
    }

  def candidates(rule), do: Enum.to_list(0..(length(rule.options) - 1))
end
