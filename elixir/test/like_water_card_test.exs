defmodule Spire.LikeWaterCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.LikeWater
  alias Spire.Content.BoardGame.Powers.LikeWater, as: Ability

  test "16 Python plays compare costs, persistent placement and no immediate Block" do
    assert Spire.CatalogFixture.verify(LikeWater, "like_water_card") == 16

    for {card, stacks} <- [{LikeWater.base(), 1}, {LikeWater.upgraded(), 2}] do
      catalog = Catalog.new(LikeWater.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert done.powers["p"]["BGLikeWaterPower"].stacks == stacks
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "p").block == 0
      assert Reactions.available(done) == []
    end
  end

  test "two full turns verify Calm-only protection, inactive stances, Wrath damage and persistence" do
    for {card, stacks} <- [{LikeWater.base(), 1}, {LikeWater.upgraded(), 2}],
        stance <- [:neutral, :calm, :wrath] do
      stance_key = if stance == :calm, do: "BGTranquility+", else: "BGCrescendo"

      copies =
        if stance == :neutral,
          do: %{"copy" => card.key},
          else: %{"copy" => card.key, "stance" => stance_key}

      hand = if stance == :neutral, do: ["copy"], else: ["copy", "stance"]
      catalog = Catalog.new(Cards.definitions(), copies)

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_zones("p", Zones.new(hand: hand))

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 3)
        ])

      combat = Combat.new(initial, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("copy")})

      combat =
        if stance == :neutral do
          combat
        else
          {next, _} = Combat.step(combat, {:play, Action.play_card("stance")})
          next
        end

      assert State.actor!(combat.state, "p").block == 0

      Enum.reduce(1..2, combat, fn round, before ->
        {waiting, trace} = Combat.step(before, :end_turn)

        {done, trace} =
          if stance == :calm do
            assert State.actor!(waiting.state, "p").hp == State.actor!(before.state, "p").hp
            [id] = Reactions.available(waiting.state)

            {next, triggered} =
              Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

            preview = Combat.preview(waiting, {:reaction, id})
            assert preview.status == :requires_chance
            assert preview.blocked_effect.op == :roll_die
            assert preview.observation.state.actors["p"].hp == State.actor!(next.state, "p").hp

            assert Enum.filter(preview.trace, &(&1.op in [:gain_block, :hit])) ==
                     Enum.filter(triggered, &(&1.op in [:gain_block, :hit]))

            assert Enum.find(triggered, &(&1.op == :gain_block)).block_gained == stacks
            {next, triggered}
          else
            if stance == :wrath do
              [id] = Reactions.available(waiting.state)
              Combat.step(waiting, {:reaction, id})
            else
              assert Reactions.available(waiting.state) == []
              {waiting, trace}
            end
          end

        enemy_hit = Enum.find(trace, &(&1.op == :hit and &1.source == "e"))
        protected = if stance == :calm, do: stacks, else: 0
        assert {enemy_hit.block_consumed, enemy_hit.hp_lost} == {protected, 3 - protected}
        loss = 3 - protected + if(stance == :wrath, do: 1, else: 0)
        assert State.actor!(done.state, "p").hp == 10 - round * loss
        assert State.actor!(done.state, "p").block == 0
        assert State.actor!(done.state, "p").energy == 3
        assert State.stance!(done.state, "p") == stance
        assert State.zones!(done.state, "p").powers == ["copy"]
        assert done.state.powers["p"]["BGLikeWaterPower"].stacks == stacks
        assert done.phase == :play
        done
      end)
    end
  end

  test "playing another physical Power crosses the former sentinel and still pays and places the copy" do
    for {card, amount} <- [{LikeWater.base(), 1}, {LikeWater.upgraded(), 2}] do
      catalog = Catalog.new(LikeWater.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {initial, _} =
        Program.run(
          initial,
          PowerChange.new(:apply_power, "p", Ability.definition(), Quantity.literal(:count, 999))
        )

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      applied = Enum.find(trace, &(&1.op == :apply_power))

      assert {applied.amount, applied.stack_change, applied.after_stacks} ==
               {amount, amount, 999 + amount}

      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").powers == ["copy"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("copy")) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end
end
