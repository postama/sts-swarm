defmodule Spire.Content.BoardGame.Cards.ShivSurrogate do
  @moduledoc "Source debug/reference Shiv definitions; physical token play is a separate non-card lifecycle."
  alias Spire.{Quantity, Shivs}

  def base,
    do: Shivs.surrogate("BGShivSurrogate", Quantity.literal(:damage, 1), upgrade: upgraded())

  def upgraded, do: Shivs.surrogate("BGShivSurrogate+", Quantity.literal(:damage, 2))
  def definitions, do: [base(), upgraded()]
end
