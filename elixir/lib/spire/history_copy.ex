defmodule Spire.HistoryCopy do
  @moduledoc "Copies the last eligible definition at the copying player's current own-card cost."
  alias Spire.{CardCopy, CardFilter, CardHistory, Program, Quantity, Target}
  @enforce_keys [:owner, :cost]
  defstruct [:owner, :cost, :target]
  @type t :: %__MODULE__{}
  def new(owner, %Quantity{unit: :energy} = cost, target \\ nil) do
    unless Target.valid?(owner) and (is_nil(target) or Target.valid?(target)),
      do: raise(ArgumentError, "invalid history copy target")

    %__MODULE__{owner: owner, cost: cost, target: target}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        Quantity.bind_targets(rule.cost, bindings),
        if(rule.target, do: Target.bind(rule.target, bindings), else: nil)
      )

  def bind(rule, amount), do: %{rule | cost: Quantity.bind(rule.cost, amount)}
  def bind_context(rule, context), do: %{rule | cost: Quantity.bind_context(rule.cost, context)}

  def mechanics(rule),
    do: %{
      op: :copy_last_matching_history,
      owner: Target.mechanics(rule.owner),
      cost: Quantity.mechanics(rule.cost),
      target: if(rule.target, do: Target.mechanics(rule.target), else: nil),
      scope: :any_player_this_turn,
      cost_rules: :copying_player_current_cost,
      eligibility: CardFilter.mechanics(CardFilter.history_copy_eligible())
    }

  def expand(state, rule, catalog) do
    cost = Quantity.evaluate(rule.cost, state, catalog)

    case CardHistory.last_match(state, rule.owner, cost, catalog) do
      nil ->
        {state, Program.sequence([]),
         [%{op: :history_copy_skipped, cost: cost, reason: :no_match}]}

      entry ->
        {state,
         CardCopy.history(rule.owner, entry.id,
           target: rule.target,
           x_energy: Quantity.literal(:energy, entry.x_energy)
         ), [%{op: :history_copy_selected, history_id: entry.id, cost: cost}]}
    end
  end
end
