defmodule Spire.HpLossGuardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    Codec,
    Effect,
    HpLossGuard,
    Program,
    Quantity,
    Resolver,
    State,
    Zones
  }

  test "guards use individual charges only on HP loss and exhaust their physical sources" do
    initial =
      State.new(%{"p" => Actor.new(:player, 9, 9, block: 2, hp_loss_cap_remaining: 4)})
      |> State.put_zones("p", Zones.new(playing: ["first", "second"]))

    guarded =
      Enum.reduce([{"first", 2}, {"second", 1}], initial, fn {card, count}, state ->
        rule = HpLossGuard.new("p", card, Quantity.literal(:count, count))
        assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
        {state, _} = Program.run(state, rule)
        {state, _} = CardMove.resolve(state, CardMove.new("p", card, :playing, :powers, :cleanup))
        state
      end)

    assert Codec.decode_state(Codec.encode_state(guarded)) == guarded

    {blocked, impact} =
      Resolver.resolve(guarded, Effect.damage("p", Quantity.literal(:damage, 2)))

    assert impact.block_consumed == 2
    assert blocked.hp_loss_guards == guarded.hp_loss_guards

    {next, direct} = Resolver.resolve(blocked, Effect.lose_hp("p", Quantity.literal(:hp, 6)))
    assert direct.hp_lost == 0
    assert direct.hp_loss_prevention == %{card: "first", remaining: 1, prevented: 4}
    assert State.actor!(next, "p").hp_loss_cap_remaining == 4

    hit = Effect.damage("p", Quantity.literal(:damage, 3))
    {next, first} = Resolver.resolve(next, hit)
    assert first.hp_loss_prevention.card == "first"
    assert State.zones!(next, "p").powers == ["second"]
    {next, second} = Resolver.resolve(next, hit)
    assert second.hp_loss_prevention.card == "second"
    assert State.zones!(next, "p").exhaust == ["first", "second"]
    {next, ordinary} = Resolver.resolve(next, hit)
    assert ordinary.hp_lost == 3
    assert State.actor!(next, "p").hp == 6
  end
end
