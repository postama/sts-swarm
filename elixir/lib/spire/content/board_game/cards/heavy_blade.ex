defmodule Spire.Content.BoardGame.Cards.HeavyBlade do
  @moduledoc """
  Heavy Blade. Base printed card: official rulebook v2.30 p.7.
  Upgrade reference: pinned cards/BGRed/BGHeavyBlade.java, commit
  6001b5c26cca103085d9cf36eb44b5f405c52cb9; printed upgrade check remains pending.
  """
  alias Spire.{Card, Program, Quantity, Target}

  def base do
    Card.new("BGHeavy Blade", Quantity.literal(:energy, 2), :attack, body(3),
      target: :enemy,
      rarity: :common,
      character: :ironclad,
      upgrade: upgraded()
    )
  end

  def upgraded do
    Card.new("BGHeavy Blade+", Quantity.literal(:energy, 2), :attack, body(5),
      target: :enemy,
      rarity: :common,
      character: :ironclad
    )
  end

  def definitions, do: [base(), upgraded()]

  defp body(strength_multiplier) do
    # Every ordinary hit already adds Strength once. Compose only the extra
    # contribution, without ever changing the capped Strength resource.
    extra =
      Quantity.resource(Target.relative(:self), :strength)
      |> Quantity.scale(strength_multiplier - 1)
      |> then(&Quantity.as(:damage, &1))

    amount = Quantity.add(Quantity.literal(:damage, 3), extra)
    Program.hits(Target.relative(:self), [Target.relative(:target)], [amount])
  end
end
