defmodule Spire.Content.BoardGame.Relics.SecretPortal do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGSecretPortalRelic", Power.new("BGSecretPortalRelic", []),
      consume_on: :equip,
      run_hooks: [
        RunItemHook.new(:equip, [RunItemEffect.new(:jump_rooms, Quantity.literal(:count, 1))])
      ]
    )
  end
end
