defmodule Spire.HaltTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Halt
  @fixtures __DIR__ |> Path.join("fixtures/halt.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "144 Python plays compare free play, both ordered grants, caps and all stances" do
    assert length(@fixtures["cases"]) == 144

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Halt.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: example["block"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      action = Action.play_card(example["key"])
      assert example["played"]
      assert CardPlay.legal_actions(initial, catalog, "p") == [action]
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").block == example["after"]["block"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.stance!(done, "p") == stance(example["after"]["stance"])
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      gains = Enum.filter(trace, &(&1.op == :gain_block))

      expected_amounts =
        if example["stance"] == "wrath",
          do: [1, if(example["key"] == "BGHalt+", do: 2, else: 1)],
          else: [1]

      assert Enum.map(gains, & &1.amount) == expected_amounts

      watched =
        Reactions.register(
          initial,
          "watch",
          Trigger.new(
            :block_gained,
            Effect.gain_energy("p", Quantity.literal(:energy, 1)),
            actor: "p"
          )
        )

      {queued, _} = CardPlay.play(watched, catalog, "p", action)
      assert length(queued.reactions.pending) == Enum.count(gains, &(&1.block_gained > 0))

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Halt.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Block-triggered stance changes cannot alter the printed Wrath condition" do
    for {card, bonus} <- [{Halt.base(), 1}, {Halt.upgraded(), 2}], from <- [:neutral, :wrath] do
      catalog = Catalog.new(Halt.definitions(), %{"copy" => card.key})
      next_stance = if from == :neutral, do: :wrath, else: :calm

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_stance("p", from)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "stance",
          Trigger.new(:block_gained, StanceChange.new("p", next_stance), actor: "p")
        )

      {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert State.stance!(queued, "p") == from
      assert State.actor!(queued, "p").block == if(from == :wrath, do: 1 + bonus, else: 1)
      assert State.zones!(queued, "p").discard == ["copy"]
      done = drain(Codec.decode_state(Codec.encode_state(queued)))
      assert State.stance!(done, "p") == next_stance
      assert State.actor!(done, "p").block == State.actor!(queued, "p").block
    end
  end

  test "Halt supplies Body Slam's Block and protects against Wrath damage before enemy damage" do
    for {card, block} <- [{Halt.base(), 2}, {Halt.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "wrath" => "BGCrescendo",
          "halt" => card.key,
          "slam" => "BGBody Slam+"
        })

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["wrath", "halt", "slam"]))

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 3)
        ])

      combat = Combat.new(initial, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("wrath")})
      {blocked, _} = Combat.step(combat, {:play, Action.play_card("halt")})
      assert State.actor!(blocked.state, "p").block == block
      {played, trace} = Combat.step(blocked, {:play, Action.play_card("slam", "e")})
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.base_amount, hit.stance_bonus, hit.amount} == {block, 1, block + 1}
      {done, trace} = Spire.CombatTestHelper.end_turn_and_resolve(played)
      penalty = Enum.find(trace, &(&1.op == :damage and &1.target == "p"))
      assert {penalty.block_consumed, penalty.hp_lost} == {1, 0}
      enemy_hit = Enum.find(trace, &(&1.op == :hit and &1.source == "e"))
      assert {enemy_hit.block_consumed, enemy_hit.hp_lost} == {block - 1, 4 - block}
      assert State.actor!(done.state, "p").hp == 6 + block
    end
  end

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id)
        drain(next)
    end
  end
end
