defmodule Spire.BashTest do
  use ExUnit.Case, async: true
  alias Spire.Content.BoardGame.Cards.Bash

  test "96 actual catalog plays verify damage-before-debuff order, caps and hit modifiers" do
    assert Spire.CatalogFixture.verify(Bash, "bash") == 96
  end
end
