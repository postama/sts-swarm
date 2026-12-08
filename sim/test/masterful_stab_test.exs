defmodule Spire.MasterfulStabTest do
  use ExUnit.Case, async: true
  alias Spire.Content.BoardGame.Cards.MasterfulStab

  test "32 Python histories verify fixed cost changes, healing persistence and affordability" do
    assert Spire.HPCostFixture.verify(MasterfulStab, "masterful_stab") == 32
  end
end
