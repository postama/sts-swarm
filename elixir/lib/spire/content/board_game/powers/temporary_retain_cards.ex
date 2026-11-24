defmodule Spire.Content.BoardGame.Powers.TemporaryRetainCards do
  @moduledoc false
  alias Spire.{Power, Spire}

  def definition do
    retain = Spire.Content.BoardGame.Powers.RetainCard.definition()
    Power.new("BGTemporaryRetainCardsPower", retain.triggers, duration: :end_turn)
  end
end
