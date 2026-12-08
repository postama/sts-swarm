defmodule Spire.DrawAndPlay do
  @moduledoc "Draws a bounded group, then chooses and attempts each free play in turn."
  alias Spire.{Autoplay, ChooseOption, Draw, Effect, Program, Quantity, State, Target}

  @enforce_keys [:owner, :count]
  defstruct [:owner, :count, :drawn]

  def new(owner, %Quantity{unit: :count} = count, drawn \\ nil) do
    unless Target.valid?(owner) and
             (is_nil(drawn) or
                (is_list(drawn) and Enum.all?(drawn, &is_binary/1) and
                   Enum.uniq(drawn) == drawn)),
           do: raise(ArgumentError, "invalid draw-and-play rule")

    %__MODULE__{owner: owner, count: count, drawn: drawn}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        Quantity.bind_targets(rule.count, bindings),
        rule.drawn
      )

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule) do
    %{
      op: :draw_and_play,
      owner: Target.mechanics(rule.owner),
      count: Quantity.mechanics(rule.count),
      drawn: rule.drawn,
      timing: :choose_each_after_previous_play,
      energy: Quantity.mechanics(Quantity.literal(:energy, 0))
    }
  end

  def expand(state, %{drawn: nil} = rule, mode) do
    count = Quantity.bind_counts(rule.count, state, mode.catalog)
    effect = Effect.draw(rule.owner, count)

    result =
      if mode.preview do
        Draw.preview_transition(state, effect, catalog: mode.catalog)
      else
        {next, result} = Draw.resolve(state, effect, catalog: mode.catalog)
        {next, [result]}
      end

    case result do
      {:chance, next, results, blocked} ->
        {:chance, next, results, Map.put(mechanics(rule), :pending_draw, blocked)}

      {next, results} ->
        drawn = Enum.flat_map(results, & &1.cards)
        body = Program.sequence([Program.reaction_checkpoint(), %{rule | drawn: drawn}])
        {next, results, body}
    end
  end

  def expand(state, rule, _mode) do
    hand = State.zones!(state, rule.owner).hand
    held = Enum.filter(rule.drawn, &(&1 in hand))

    options =
      for copy <- held do
        Program.sequence([
          Autoplay.new(rule.owner, copy, :hand, on_skip: :discard),
          Program.reaction_checkpoint(),
          %{rule | drawn: List.delete(held, copy)}
        ])
      end

    body =
      case options do
        [] -> Program.sequence([])
        [only] -> only
        _ -> ChooseOption.new(rule.owner, options)
      end

    {state, [], body}
  end
end
