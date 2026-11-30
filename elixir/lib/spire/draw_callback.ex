defmodule Spire.DrawCallback do
  @moduledoc "Mandatory, deterministic source-card work performed before recording its draw event."
  alias Spire.{CardMove, CardRef, Catalog, Effect, Program, Target}

  def validate!(nil), do: nil
  def validate!(%Program{op: :sequence, arguments: rules}), do: Enum.each(rules, &validate!/1)

  def validate!(%Program{op: :conditional, arguments: [_condition, yes, no]}) do
    validate!(yes)
    validate!(no)
  end

  def validate!(%Effect{op: op, target: target})
      when op not in [:draw, :roll_die, :reroll_enemy_die] do
    unless target == Target.relative(:self),
      do: raise(ArgumentError, "immediate draw effects must target their owner")
  end

  def validate!(%CardMove{owner: owner, card: card, from: :hand, to: to})
      when to in [:draw, :discard, :exhaust] do
    unless owner == Target.relative(:self) and card == CardRef.relative(:source),
      do: raise(ArgumentError, "immediate draw transfers must move their own drawn copy")
  end

  def validate!(_),
    do: raise(ArgumentError, "immediate draw callbacks cannot suspend, draw, or use chance")

  def resolve(state, _owner, _copy, nil), do: {state, []}

  def resolve(state, owner, copy, %Catalog{} = catalog) do
    case Catalog.card!(catalog, state, copy).on_draw do
      nil ->
        {state, []}

      body ->
        body = Program.bind_targets(body, %{self: owner, source_card: copy})
        Program.run(state, body, catalog: catalog, combat: true)
    end
  end
end
