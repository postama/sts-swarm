defmodule Spire.CatalogExportTest do
  use ExUnit.Case, async: true

  alias Spire.{CatalogExport, Neow}
  alias Spire.Content.BoardGame.{Cards, Encounters, Events, Monsters, Potions, Powers, Relics}

  test "exports complete deterministic board-game catalog as canonical JSON" do
    first = CatalogExport.encode()
    second = CatalogExport.encode()
    assert first == second

    decoded = JSON.decode!(first)
    assert decoded["version"] == 1
    assert map_size(decoded["cards"]) == map_size(Cards.all())
    assert map_size(decoded["powers"]) == map_size(Powers.all())
    assert map_size(decoded["potions"]) == map_size(Potions.all())
    assert length(decoded["potion_physical_copies"]) == 29
    assert map_size(decoded["relics"]) == map_size(Relics.all())
    assert map_size(decoded["monsters"]) == map_size(Monsters.all())
    assert map_size(decoded["encounters"]) == length(Encounters.keys())
    assert map_size(decoded["enemy_pools"]) == map_size(Encounters.pools())
    assert map_size(decoded["events"]) == map_size(Events.all())
    assert length(decoded["neow"]["pool_colorless"]) == length(Neow.pool(true))
    assert map_size(decoded["neow"]["definitions"]) == length(Neow.pool(true))
    assert map_size(decoded["maps"]["ending"]) == 14

    strike = decoded["cards"]["BGStrike_R"]
    assert strike["$struct"] == "Spire.Card"
    assert strike["upgrade"]["$struct"] == "Spire.Card"
    assert strike["body"]["$struct"] == "Spire.Program"
  end
end
