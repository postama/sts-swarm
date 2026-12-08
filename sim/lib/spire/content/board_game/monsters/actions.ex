defmodule Spire.Content.BoardGame.Monsters.Actions do
  @moduledoc false
  alias Spire.{CardSupply, Effect, EnemyMove, EnemySelection, Program, Quantity, Target}

  def move(effects, options \\ []) do
    {intent, options} = Keyword.pop(options, :intent, [])
    {facing, options} = Keyword.pop(options, :facing)

    EnemyMove.new(
      Program.sequence(effects),
      Keyword.merge(options,
        intent: Program.sequence(intent),
        facing: facing && Program.sequence(facing)
      )
    )
  end

  def hit(amounts, scope \\ :row) do
    Program.hits(
      target(:self),
      [target(scope)],
      Enum.map(amounts, &Quantity.literal(:damage, &1))
    )
  end

  def block(amount, scope \\ :self),
    do: Effect.gain_block(target(scope), Quantity.literal(:block, amount))

  def strength(amount, scope \\ :self),
    do: Effect.gain_strength(target(scope), Quantity.literal(:strength, amount))

  def weak(amount, scope \\ :row),
    do: Effect.apply_weak(target(scope), Quantity.literal(:weak, amount))

  def vulnerable(amount, scope \\ :row),
    do: Effect.apply_vulnerable(target(scope), Quantity.literal(:vulnerable, amount))

  def heal(amount, scope), do: Effect.heal(target(scope), Quantity.literal(:hp, amount))

  def status(card, count, destination, scope),
    do: CardSupply.new(target(scope), card, Quantity.literal(:count, count), destination)

  def die_moves(pattern, actions) do
    symbols = String.to_charlist(pattern)
    faces_per_action = div(6, length(symbols))

    Enum.zip_with(symbols, Enum.chunk_every(1..6, faces_per_action), fn symbol, faces ->
      move(Map.fetch!(actions, symbol), faces: faces)
    end)
  end

  defp target(:row), do: Target.relative(:target)
  defp target(:party), do: Target.relative(:all_players)
  defp target(:self), do: Target.relative(:self)
  defp target(:all_enemies), do: EnemySelection.all()
end
