defmodule Spire.Content.BoardGame.Monsters.Triggered do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed
  alias Spire.Content.BoardGame.Powers.{Enraged, Flight, OrbWalker, Ritual, SporeCloud}
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    [cultist()] ++ nob_variants() ++ byrd_variants() ++ fungi_variants() ++ orb_walkers()
  end

  defp cultist do
    pattern = EnemyPattern.new(script: [move([hit([1])])], setup: power(Ritual.definition()))
    EnemyDefinition.new("BGCultist", 9, pattern)
  end

  defp nob_variants do
    for {suffix, hp, opening, follow_up} <- [
          {"", 14, [], []},
          {"_a1", 17, [], [strength(1)]},
          {"_a12", 19, [hit([1], :party)], [strength(1)]}
        ] do
      pattern =
        EnemyPattern.new(
          script: [
            move([power(Enraged.definition()) | opening]),
            move([hit([3], :party) | follow_up])
          ]
        )

      EnemyDefinition.new("BGGremlinNob" <> suffix, hp, pattern)
    end
  end

  defp byrd_variants do
    actions = %{?1 => [hit([1, 1])], ?3 => [hit([3])], ?S => [strength(1)]}

    for {pattern, hp} <- [{"S13", 4}, {"S31", 4}, {"31S", 4}, {"1S3", 5}] do
      EnemyDefinition.new(
        "BGByrd_#{pattern}_#{hp}",
        hp,
        EnemyPattern.new(
          die_moves: die_moves(pattern, actions),
          setup: power(Flight.definition())
        )
      )
    end
  end

  defp fungi_variants do
    for {pattern, hp, growth} <- [{"21S", 5, 2}, {"S21", 5, 2}, {"s2!", 6, 1}] do
      actions = %{
        ?1 => [hit([1], :party), strength(1)],
        ?! => [hit([1]), strength(1)],
        ?2 => [hit([2])],
        ?S => [strength(growth)],
        ?s => [strength(growth)]
      }

      EnemyDefinition.new(
        "BGFungiBeast_" <> pattern,
        hp,
        EnemyPattern.new(
          die_moves: die_moves(pattern, actions),
          setup: power(SporeCloud.definition())
        )
      )
    end
  end

  defp orb_walkers do
    actions = %{
      ?2 => [hit([2]), strength(1)],
      ?3 => [hit([3]), status(Dazed.base(), 1, :draw_top, :row)]
    }

    for pattern <- ["23", "32"] do
      EnemyDefinition.new(
        "BGOrb Walker_" <> pattern,
        22,
        EnemyPattern.new(
          die_moves: die_moves(pattern, actions),
          setup: power(OrbWalker.definition())
        )
      )
    end
  end

  defp power(definition) do
    PowerChange.new(:apply_power, Target.relative(:self), definition, Quantity.literal(:count, 1))
  end

  defp die_moves(pattern, actions) do
    symbols = String.to_charlist(pattern)
    faces_per_action = div(6, length(symbols))

    Enum.zip_with(symbols, Enum.chunk_every(1..6, faces_per_action), fn symbol, faces ->
      move(Map.fetch!(actions, symbol), faces: faces)
    end)
  end
end
