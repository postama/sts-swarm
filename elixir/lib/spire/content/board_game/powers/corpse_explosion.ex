defmodule Spire.Content.BoardGame.Powers.CorpseExplosion do
  @moduledoc "Corpse Explosion's row damage on defeat; Python/imported text and official once-only FAQ."
  alias Spire.{Condition, Effect, EnemySelection, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    source = Target.relative(:source_player)

    damage =
      Effect.damage_from(
        source,
        EnemySelection.row(own),
        Quantity.as(:damage, Quantity.power(:stacks))
      )

    other =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BoardGame:BGCorpseExplosionPower", [
      Trigger.new(:actor_defeated, damage, actor: own, condition: other)
    ])
  end
end
