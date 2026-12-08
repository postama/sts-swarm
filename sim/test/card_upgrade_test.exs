defmodule Spire.CardUpgradeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Quantity,
    State,
    Target,
    Zones
  }

  test "upgrade changes one physical copy while retaining explicit mechanical definitions" do
    upgraded =
      Card.new(
        "base+",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2)),
        rarity: :common,
        character: :ironclad
      )

    base =
      Card.new(
        "base",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1)),
        upgrade: upgraded,
        rarity: :common,
        character: :ironclad
      )

    catalog = Catalog.new([base, upgraded], %{"a" => "base", "b" => "base"})
    next = Catalog.upgrade_copy(catalog, "a")
    assert Catalog.card!(next, "a") == upgraded
    assert Catalog.card!(next, "b") == base
    assert Card.upgraded(base) == upgraded
    assert_raise ArgumentError, fn -> Card.upgraded(upgraded) end

    state =
      State.new(%{"player" => Actor.new(:player, 5, 10), "enemy" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("player", Zones.new(hand: ["a", "b"]))

    assert CardPlay.legal_actions(state, next, "player") == [Action.play_card("a")]
    {played, _} = CardPlay.play(state, next, "player", Action.play_card("a"))
    assert State.actor!(played, "player").block == 2
    assert State.zones!(played, "player").hand == ["b"]
    assert Codec.decode_catalog(Codec.encode_catalog(next)) == next
    assert Codec.decode_card(Codec.encode_card(base)) == base
    renamed = %{base | key: "different", upgrade: %{upgraded | key: "different+"}}
    assert Card.mechanics(renamed) == Card.mechanics(base)
    assert Card.mechanics(base).upgrade.cost.value == 0
  end

  test "metadata is explicit, tags are a set and incompatible upgrade registrations fail" do
    body = Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
    upgraded = Card.new("u", Quantity.literal(:energy, 0), :skill, body)

    base =
      Card.new("b", Quantity.literal(:energy, 1), :skill, body,
        upgrade: upgraded,
        tags: [:starter_defend, :starter_strike],
        rarity: :basic
      )

    assert base.tags == [:starter_defend, :starter_strike]
    assert Card.new("BGHeavy Blade", Quantity.literal(:energy, 1), :skill, body).rarity == nil

    assert_raise ArgumentError, fn ->
      Catalog.upgrade_copy(Catalog.new([base], %{"a" => "b"}), "a")
    end

    assert_raise ArgumentError, fn ->
      Catalog.new([base, %{upgraded | cost: Quantity.literal(:energy, 2)}], %{})
    end

    assert_raise ArgumentError, fn ->
      Card.new("u", Quantity.literal(:energy, 1), :skill, body, upgrade: upgraded)
    end
  end
end
