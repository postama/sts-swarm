defmodule Spire.Content.BoardGame.Powers.Evolve do
  @moduledoc "Board-game-status draw callback; recorded printed correction/Python reference, fresh printed check pending."
  alias Spire.{CardFilter, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    body = Effect.draw(own, Quantity.power(:stacks))

    trigger =
      Trigger.new(:card_drawn, body, actor: own, card_filter: CardFilter.tag(:board_game_status))

    Power.new("Evolve", [trigger])
  end
end
