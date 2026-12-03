defmodule Spire.Content.BoardGame.AssetsTest do
  use ExUnit.Case, async: true

  alias Spire.Content.BoardGame.{Assets, Cards, Potions, Relics}

  test "every mapped asset key exists in the board-game catalog" do
    known_keys =
      MapSet.new(
        Map.keys(Cards.all()) ++
          Map.keys(Potions.all()) ++
          Map.keys(Relics.all())
      )

    mapped = Assets.all()
    assert map_size(mapped) == 655

    unknown =
      mapped
      |> Map.keys()
      |> Enum.reject(&MapSet.member?(known_keys, &1))

    assert unknown == []
  end

  test "covers all playable character cards, upgrades, and potions" do
    character_cards =
      Cards.definitions()
      |> Enum.filter(&(&1.character in [:ironclad, :silent, :defect, :watcher]))
      |> Enum.reject(&(&1.key in ["BGIronWaveShield", "BGIronWaveSpear"]))

    missing_cards =
      character_cards
      |> Enum.map(& &1.key)
      |> Enum.reject(&Assets.image_url/1)

    assert missing_cards == []

    missing_potions =
      Potions.all()
      |> Map.keys()
      |> Enum.reject(&Assets.image_url/1)

    assert missing_potions == []
  end

  test "resolves URLs and local paths for keys and structs" do
    heavy_blade = Cards.fetch!("BGHeavy Blade")
    heavy_blade_plus = Cards.fetch!("BGHeavy Blade+")
    fire_potion = Potions.fetch!("BGFire Potion")

    assert Assets.image_url(heavy_blade) ==
             "https://rustywolf.github.io/sts/assets/images/ironclad/normal/23.png"

    assert Assets.image_url(heavy_blade_plus) ==
             "https://rustywolf.github.io/sts/assets/images/ironclad/normal/upgraded/23.png"

    assert Assets.image_url!(fire_potion) ==
             "https://rustywolf.github.io/sts/assets/images/potions/3.png"

    assert Assets.local_path(heavy_blade, "/tmp/cards") == "/tmp/cards/ironclad/normal/23.png"
    assert Assets.image_url("UnknownKey") == nil
    assert Assets.relative_path("UnknownKey") == :error
    assert Assets.local_path("UnknownKey", "/tmp/cards") == nil

    assert_raise KeyError, fn ->
      Assets.image_url!("UnknownKey")
    end
  end
end
