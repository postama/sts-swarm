defmodule Spire.BloodForBloodTest do
  use ExUnit.Case, async: true
  alias Spire.Content.BoardGame.Cards.BloodForBlood

  test "32 Python histories verify fixed discounts, healing persistence and affordability" do
    assert Spire.HPCostFixture.verify(BloodForBlood, "blood_for_blood") == 32
  end
end
