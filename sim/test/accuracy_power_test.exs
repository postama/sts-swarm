defmodule Spire.AccuracyPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Power,
    PowerChange,
    Program,
    Quantity,
    Shivs,
    State,
    Target,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.{Accuracy, SimmeringFury}
  @fixtures __DIR__ |> Path.join("fixtures/shiv_bonuses.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)

  defp change(n, owner \\ "p", op \\ :apply_power),
    do: PowerChange.new(op, owner, Accuracy.definition(), count(n))

  test "registered Accuracy reproduces 432 Python token and ordinary Attack outcomes" do
    assert Powers.fetch!("BGAccuracy") == Accuracy.definition()

    card =
      Card.new(
        "ordinary",
        Quantity.literal(:energy, 0),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 1)
        ]),
        target: :enemy
      )

    catalog = Catalog.new([card], %{"ordinary" => "ordinary"})

    for example <- @fixtures["cases"] do
      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, strength: 2, weak: example["weak"]),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: ["ordinary"]))
        |> Shivs.put("p", 2)

      {state, _} = Program.run(state, change(example["stacks"]))

      Enum.zip([:shiv, :ordinary, :shiv], example["steps"])
      |> Enum.reduce(state, fn {action, expected}, current ->
        {done, trace} =
          if action == :shiv,
            do: Program.run(current, Shivs.use("p", "e")),
            else: CardPlay.play(current, catalog, "p", Action.play_card("ordinary", "e"))

        if action == :shiv,
          do:
            assert(
              Program.preview(current, Shivs.use("p", "e")) == %{
                observation: State.observe(done),
                trace: trace
              }
            )

        enemy = State.actor!(done, "e")
        player = State.actor!(done, "p")

        assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
                 {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                  expected["energy"]}

        assert {Shivs.count(done, "p"), TurnStats.get(done, "p").cards_played,
                TurnStats.get(done, "p").attacks_played} ==
                 {expected["shivs"], expected["cards"], expected["attacks"]}

        assert State.zones!(done, "p").hand == expected["hand"]
        assert State.zones!(done, "p").discard == expected["discard"]
        assert done.rng.state == expected["rng_state"]
        assert Codec.decode_state(Codec.encode_state(done)) == done
        done
      end)
    end
  end

  test "Accuracy stacks additively without a cap, remains owner-scoped, and removal changes future uses" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 2),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })

    {state, _} = Program.run(state, Program.sequence([change(1), change(2), change(4, "q")]))
    assert state.powers["p"]["BGAccuracy"].stacks == 3
    assert Power.hit_bonus(state, "p", :shiv_token) == 3
    assert Power.hit_bonus(state, "q", :shiv_token) == 4
    assert Power.hit_bonus(state, "p") == 0
    assert State.actor!(state, "p").strength == 2
    assert state.reactions.triggers == %{}
    {state, _} = Program.run(state, change(2, "p", :remove_power))
    assert Power.hit_bonus(state, "p", :shiv_token) == 1
    {state, _} = Program.run(state, change(1, "p", :remove_power))
    assert Power.hit_bonus(state, "p", :shiv_token) == 0
    assert Power.mechanics(Accuracy.definition()).max_stacks == nil

    assert Power.mechanics(%{Accuracy.definition() | key: "renamed"}) ==
             Power.mechanics(Accuracy.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(3))) == change(3)
  end

  test "Accuracy and Simmering Fury compose for overflow Shivs in Wrath" do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_stance("p", :wrath)
      |> Shivs.put("p", 5)

    {state, _} =
      Program.run(
        state,
        Program.sequence([
          change(2),
          PowerChange.new(:apply_power, "p", SimmeringFury.definition(), count(3)),
          Shivs.gain("p", count(1))
        ])
      )

    {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(state)), ["e"])
    assert Choices.preview(state, ["e"]) == %{observation: State.observe(done), trace: trace}
    assert State.actor!(done, "e").hp == 93
    assert Shivs.count(done, "p") == 5
    assert TurnStats.get(done, "p").attacks_played == 1
    assert TurnStats.get(done, "p").cards_played == 0
  end
end
