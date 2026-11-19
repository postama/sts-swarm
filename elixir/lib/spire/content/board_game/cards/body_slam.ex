defmodule Spire.Content.BoardGame.Cards.BodySlam do
  @moduledoc """
  Body Slam and upgrade; pinned BGRed/BGBodySlam.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/body_slam.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGBody Slam", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBody Slam+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)
    damage = Quantity.as(:damage, Quantity.resource(own, :block))

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :attack,
      Program.hits(own, [Target.relative(:target)], [damage]),
      options ++ [target: :enemy, rarity: :common, character: :ironclad]
    )
  end
end
