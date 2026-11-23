defmodule Spire.ExplicitCopyPlayTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp state(draw, hand \\ []) do
    State.new(%{"p" => Actor.new(:player, 10, 10, energy: 6), "e" => Actor.new(:enemy, 100, 100)})
    |> State.put_zones("p", Zones.new(draw: draw, known_draw: Enum.sort(draw), hand: hand))
  end

  test "216 actual source search and queued-copy scenarios verify free play, conditions, cleanup and RNG" do
    assert Spire.SearchPlayFixture.verify("search_double") == 216
  end

  test "explicit copies leave waiting Power multipliers for the next valid card" do
    body =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 3)
      ])

    card = Card.new("attack", Quantity.literal(:energy, 2), :attack, body, target: :enemy)
    catalog = Catalog.new([card], %{"probe" => card.key, "next" => card.key})

    {initial, _} =
      PowerChange.resolve(
        state(["probe"], ["next"]),
        PowerChange.new(
          :apply_power,
          "p",
          Powers.DoubleAttack.definition(),
          Quantity.literal(:count, 2)
        )
      )

    rule = Autoplay.new("p", "probe", :draw, copies: 1, cleanup: :exhaust_after_play)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {done, _} = Program.run(initial, rule, catalog: catalog, combat: true)
    assert State.actor!(done, "e").hp == 94
    assert State.actor!(done, "p").energy == 6
    assert done.powers["p"]["BGDouble Attack"].stacks == 2
    assert State.zones!(done, "p").exhaust == ["probe"]
    {next, _} = CardPlay.play(done, catalog, "p", Action.play_card("next", "e"))
    assert State.actor!(next, "e").hp == 88
    assert next.powers["p"]["BGDouble Attack"].stacks == 1
  end

  test "forced Exhaust overrides Tantrum's explicit topdeck movement after both plays" do
    card = Cards.Tantrum.base()
    catalog = Catalog.new([card], %{"probe" => card.key})

    for {copies, cleanup} <- [{0, :exhaust_unless_power}, {1, :exhaust_after_play}] do
      {done, _} =
        Program.run(
          state(["probe"]),
          Autoplay.new("p", "probe", :draw, copies: copies, cleanup: cleanup),
          catalog: catalog,
          combat: true
        )

      assert State.zones!(done, "p").draw == []
      assert State.zones!(done, "p").exhaust == ["probe"]
      assert State.zones!(done, "p").known_top == []
      assert State.zones!(done, "p").known_draw == []
      assert TurnStats.get(done, "p").cards_exhausted == 1
      assert TurnStats.get(done, "p").attacks_played == copies + 1
    end
  end

  test "nested Scry choices retain original, copy and forced Exhaust cleanup through worker exchange" do
    card = Cards.ThirdEye.base()
    tail = Card.new("tail", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card, tail], %{"probe" => card.key, "tail" => tail.key})
    rule = Autoplay.new("p", "probe", :draw, copies: 1, cleanup: :exhaust_after_play)
    {first, _} = Program.run(state(["tail", "probe"]), rule, catalog: catalog)
    assert State.zones!(first, "p").playing |> length() == 2
    {second, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(first)), [])
    assert State.zones!(second, "p").playing == ["probe"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(second)), [])
    assert State.zones!(done, "p").exhaust == ["probe"]
    assert State.actor!(done, "p").block == 4
    assert done.card_copies == %{}
  end

  test "unknown direct draw-source play previews stop before reading its definition" do
    initial = state(["secret"]) |> State.put_zones("p", Zones.new(draw: ["secret"]))
    preview = Program.preview(initial, Autoplay.new("p", "secret", :draw, copies: 1))
    assert preview.status == :requires_chance
    assert preview.blocked_effect.unknown_source
    assert preview.trace == []
    assert preview.observation == State.observe(initial)
    assert_raise ArgumentError, fn -> Autoplay.new("p", "secret", :draw, copies: -1) end

    assert_raise ArgumentError, fn ->
      Autoplay.new("p", "secret", :draw, copies: 1, body: Program.sequence([]))
    end
  end
end
