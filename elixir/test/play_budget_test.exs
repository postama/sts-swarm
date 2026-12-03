defmodule Spire.PlayBudgetTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.{ThirdEye, Weave}
  @fixtures __DIR__ |> Path.join("fixtures/play_budget.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)

  defp budget(options \\ []),
    do:
      Power.new(
        "budget",
        [],
        Keyword.merge(
          [
            restriction: Spire.PowerRestriction.card_play_budget(exempt_tags: [:shiv]),
            stacking: :replace
          ],
          options
        )
      )

  defp change(power, n, owner \\ "p", op \\ :apply_power),
    do: PowerChange.new(op, owner, power, count(n))

  defp state(zones, seed \\ 42),
    do:
      State.new(
        %{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "q" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 100, 100)
        },
        seed
      )
      |> State.put_zones("p", zones)

  defp idle,
    do:
      Card.new(
        "idle",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
      )

  defp remaining(state), do: get_in(state.powers, ["p", "budget", :stacks])

  defp snapshot(state, catalog, expected) do
    assert remaining(state) == expected["remaining"]
    assert Map.has_key?(Map.get(state.powers, "p", %{}), "budget") == expected["present"]
    assert Enum.map(CardPlay.legal_actions(state, catalog, "p"), & &1.copy) == expected["legal"]
    zones = State.zones!(state, "p")
    assert {zones.hand, zones.discard} == {expected["hand"], expected["discard"]}
    assert State.actor!(state, "p").block == expected["block"]
    assert State.actor!(state, "p").energy == expected["energy"]
    assert TurnStats.get(state, "p").cards_played == expected["cards"]
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "24 Python sequences compare 144 play attempts, zero gates and reapplication" do
    copies = Map.new(0..5, &{"c#{&1}", "idle"})
    catalog = Catalog.new([idle()], copies)

    for example <- @fixtures["cases"] do
      initial = state(Zones.new(hand: Enum.map(0..5, &"c#{&1}")), example["seed"])
      {initial, _} = Program.run(initial, change(budget(), example["initial"]))

      example["steps"]
      |> Enum.with_index()
      |> Enum.reduce(initial, fn {step, index}, current ->
        current =
          if index == 2 and example["reapply"] != :null do
            {next, _} = Program.run(current, change(budget(), example["reapply"]))
            next
          else
            current
          end

        snapshot(current, catalog, step["before"])

        done =
          if step["played"] do
            action = Action.play_card(hd(State.zones!(current, "p").hand))
            {next, trace} = CardPlay.play(current, catalog, "p", action)

            assert CardPlay.preview(current, catalog, "p", action) == %{
                     observation: State.observe(next),
                     trace: trace
                   }

            assert Enum.count(trace, &(&1.op == :card_play_budget_spent)) == 1
            next
          else
            assert_raise ArgumentError, fn ->
              CardPlay.play(
                current,
                catalog,
                "p",
                Action.play_card(hd(State.zones!(current, "p").hand))
              )
            end

            current
          end

        snapshot(done, catalog, step["after"])
        done
      end)
    end
  end

  test "a Scry source reserves its play before replacement Weaves and the last allowed play still completes" do
    catalog =
      Catalog.new(
        ThirdEye.definitions() ++ Weave.definitions() ++ [idle()],
        %{"eye" => "BGThirdEye", "w1" => "BGWeave", "w2" => "BGWeave", "held" => "idle"}
      )

    for allowance <- 1..3 do
      initial = state(Zones.new(hand: ["eye", "held"], draw: ["w2", "w1"]))
      {initial, _} = Program.run(initial, change(budget(), allowance))
      {waiting, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("eye"))
      assert remaining(waiting) == allowance - 1

      assert hd(Enum.filter(trace, &(&1.op == :card_play_budget_spent))).after_stacks ==
               allowance - 1

      assert waiting.pending_choice != nil
      waiting = Codec.decode_state(Codec.encode_state(waiting))
      {done, trace} = Choices.resolve(waiting, ["w1", "w2"], combat: true)

      assert Choices.preview(waiting, ["w1", "w2"], combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert remaining(done) == 0
      assert State.actor!(done, "e").hp == 100 - 6 * (allowance - 1)
      assert State.zones!(done, "p").discard == ["w1", "w2", "eye"]
      assert State.zones!(done, "p").scry == []
      assert TurnStats.get(done, "p").cards_played == allowance
      assert CardPlay.legal_actions(done, catalog, "p") == []
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "zero remains active over turn reset, reapplication reopens it and explicit removal or expiry clears it" do
    catalog = Catalog.new([idle()], %{"a" => "idle", "b" => "idle"})
    {initial, _} = Program.run(state(Zones.new(hand: ["a", "b"])), change(budget(), 1))
    {zero, _} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    assert remaining(Reactions.reset_turn(zero)) == 0
    assert CardPlay.legal_actions(Reactions.reset_turn(zero), catalog, "p") == []
    {unchanged, _} = Program.run(zero, change(budget(), 0))
    assert unchanged == zero
    {reopened, _} = Program.run(zero, change(budget(), 4))
    assert remaining(reopened) == 4
    assert CardPlay.legal_actions(reopened, catalog, "p") == [Action.play_card("b")]
    {cleared, _} = Program.run(zero, change(budget(), 0, "p", :remove_power))
    assert Map.get(cleared.powers, "p", %{}) == %{}
    assert CardPlay.legal_actions(cleared, catalog, "p") == [Action.play_card("b")]
    temporary = budget(duration: :end_turn)
    {initial, _} = Program.run(state(Zones.new(hand: ["a", "b"])), change(temporary, 1))
    {zero, _} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    {expired, _} = PowerChange.expire_after_end_turn(zero, "p")
    assert Map.get(expired.powers, "p", %{}) == %{}
    assert CardPlay.legal_actions(expired, catalog, "p") == [Action.play_card("b")]
  end

  test "independent owner budgets all consume; a remaining zero group still blocks until removed" do
    a = budget()
    b = %{a | key: "other"}
    catalog = Catalog.new([idle()], %{"a" => "idle", "b" => "idle"})

    {initial, _} =
      Program.run(
        state(Zones.new(hand: ["a", "b"])),
        Program.sequence([change(a, 2), change(b, 1), change(a, 5, "q")])
      )

    {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    assert remaining(done) == 1
    assert done.powers["p"]["other"].stacks == 0
    assert done.powers["q"]["budget"].stacks == 5
    assert Enum.count(trace, &(&1.op == :card_play_budget_spent)) == 2
    assert CardPlay.legal_actions(done, catalog, "p") == []
    {removed, _} = Program.run(done, change(b, 0, "p", :remove_power))
    {last, _} = CardPlay.play(removed, catalog, "p", Action.play_card("b"))
    assert remaining(last) == 0
  end

  test "Shiv-tagged plays are exempt from spending; zero still gates ordinary card actions" do
    shiv = %{idle() | key: "shiv", tags: [:shiv]}
    catalog = Catalog.new([idle(), shiv], %{"shiv" => "shiv", "ordinary" => "idle"})
    {initial, _} = Program.run(state(Zones.new(hand: ["shiv", "ordinary"])), change(budget(), 1))
    {exempt, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("shiv"))
    assert remaining(exempt) == 1
    refute Enum.any?(trace, &(&1.op == :card_play_budget_spent))
    {spent, _} = CardPlay.play(exempt, catalog, "p", Action.play_card("ordinary"))
    assert remaining(spent) == 0
  end

  test "depletion removes future trigger matches while preserving queued snapshots" do
    power =
      Power.new(
        "budget",
        [
          Trigger.new(
            :turn_end,
            Effect.gain_block(
              Target.relative(:self),
              Quantity.as(:block, Quantity.power(:stacks))
            ),
            actor: Target.relative(:self)
          )
        ],
        restriction: Spire.PowerRestriction.card_play_budget(exempt_tags: [:shiv])
      )

    {initial, _} = Program.run(state(Zones.new()), change(power, 1))
    queued = Reactions.record(initial, Event.new(:turn_end, "p", count(1)))
    {spent, _} = PowerChange.consume_card_play(queued, "p", idle())
    assert remaining(spent) == 0
    assert spent.reactions.triggers == %{}
    assert length(spent.reactions.pending) == 1
    again = Reactions.record(spent, Event.new(:turn_end, "p", count(1)))
    assert length(again.reactions.pending) == 1
    [id] = Reactions.available(again)
    {done, _} = Reactions.resolve(again, id)
    assert State.actor!(done, "p").block == 1
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "policy spending and exemptions compose with independent stacking and duration" do
    restriction =
      Spire.PowerRestriction.card_play_budget(
        spend: 2,
        minimum_to_play: 2,
        exempt_tags: [:starter_strike]
      )

    power = budget(restriction: restriction, stacking: :add, duration: :end_turn)
    assert Codec.decode_rule(Codec.encode_rule(change(power, 2))) == change(power, 2)

    {state, _} =
      Program.run(state(Zones.new()), Program.sequence([change(power, 2), change(power, 1)]))

    {exempt, []} = PowerChange.consume_card_play(state, "p", %{idle() | tags: [:starter_strike]})
    assert exempt == state
    {spent, [result]} = PowerChange.consume_card_play(state, "p", idle())
    assert result.amount == 2
    assert remaining(spent) == 1
    assert Power.card_play_blocked?(spent, "p", idle())
    {expired, _} = PowerChange.expire_after_end_turn(spent, "p")
    assert expired.powers == %{}
  end

  test "an exempt tagged card remains playable when a budget reaches zero" do
    regular = idle()
    exempt = %{regular | key: "exempt", tags: [:shiv]}

    catalog =
      Catalog.new([regular, exempt], %{"a" => regular.key, "b" => exempt.key, "c" => regular.key})

    {state, _} = Program.run(state(Zones.new(hand: ["a", "b", "c"])), change(budget(), 1))
    {spent, _} = CardPlay.play(state, catalog, "p", Action.play_card("a"))
    assert remaining(spent) == 0
    assert CardPlay.legal_actions(spent, catalog, "p") == [Action.play_card("b")]
    {played, _} = CardPlay.play(spent, catalog, "p", Action.play_card("b"))
    assert remaining(played) == 0
    assert State.actor!(played, "p").block == 2
  end

  test "typed budget rules and zero-state validation survive exchange without turning zero into absence" do
    power = budget()
    mechanics = Power.mechanics(power).restriction
    assert mechanics.spend == %{op: :literal, unit: :count, value: 1}
    assert mechanics.minimum_to_play == mechanics.spend
    assert mechanics.resource == :card_plays_remaining
    assert mechanics.consume_at == :card_start
    assert Power.mechanics(%{power | key: "renamed"}) == Power.mechanics(power)
    document = change(power, 1) |> Codec.encode_rule() |> :json.decode()
    bad = put_in(document, ["payload", "power", "restriction", "spend", "value"], 2)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    invalid = %{
      state(Zones.new())
      | powers: %{"p" => %{"plain" => %{definition: Power.new("plain", []), stacks: 0}}}
    }

    assert_raise ArgumentError, fn -> PowerChange.validate_state!(invalid) end
    assert_raise ArgumentError, fn -> Power.new("bad", [], restriction: 1) end
  end
end
