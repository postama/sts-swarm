defmodule Spire.Content.BoardGame.Relics.Omamori do
  @moduledoc false
  alias Spire.{Power, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGOmamori", Power.new("BGOmamori", []),
      run_hooks: [RunItemHook.new(:passive, [RunItemEffect.new(:block_curses)])]
    )
  end
end
