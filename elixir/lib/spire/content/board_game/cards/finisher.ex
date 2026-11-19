defmodule Spire.Content.BoardGame.Cards.Finisher do
  @moduledoc """
  Finisher and upgrade; pinned BGGreen/BGFinisher.java and
  BGDamagePerAttackPlayedAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed checks remain pending; Shivs/replays remain separate ports.
  """
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGFinisher", 1, upgrade: upgraded())
  def upgraded, do: definition("BGFinisher+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(
        own,
        [Target.relative(:target)],
        [Quantity.literal(:damage, damage)],
        Quantity.turn_stat(own, :attacks_played)
      ),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
