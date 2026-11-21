defmodule Spire.NoxiousFumesPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    ChooseEnemy,
    Choices,
    Codec,
    Combat,
    Effect,
    Event,
    Poison,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.{DemonForm, NoxiousFumes}
  @fixtures __DIR__ |> Path.join("fixtures/noxious_fumes.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)

  defp change(n, op \\ :apply_power),
    do: PowerChange.new(op, "p", NoxiousFumes.definition(), count(n))

  defp event(owner \\ "p"), do: Event.new(:turn_start, owner, count(1))

  defp initial,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e0" => Actor.new(:enemy, 100, 100),
        "e1" => Actor.new(:enemy, 100, 100)
      })

  test "24 Python callbacks compare all 48 target choices and shared-pool outcomes" do
    assert length(@fixtures["cases"]) == 24
    assert Powers.fetch!("BGNoxiousFumes") == NoxiousFumes.definition()

    for example <- @fixtures["cases"] do
      state = State.new(initial().actors, example["seed"])

      {state, _} =
        Program.run(
          state,
          Program.sequence([
            Effect.apply_poison("e0", Quantity.literal(:poison, example["target"])),
            Effect.apply_poison("e1", Quantity.literal(:poison, example["other"])),
            change(example["stacks"])
          ])
        )

      queued = Reactions.record(state, event())
      [id] = Reactions.available(queued)
      {waiting, trace} = Reactions.resolve(queued, id)
      assert Reactions.preview(queued, id) == Choices.result(waiting, trace)
      assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")

      for result <- example["choices"] do
        {done, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e#{result["target"]}")

        assert Choices.preview(waiting, "e#{result["target"]}") == %{
                 observation: State.observe(done),
                 trace: trace
               }

        for {enemy, i} <- Enum.with_index(result["after"]["enemies"]) do
          assert State.actor!(done, "e#{i}").hp == enemy["hp"]
          assert Poison.count(done, "e#{i}") == enemy["poison"]
        end

        assert done.powers["p"]["BGNoxiousFumes"].stacks == result["after"]["stacks"]
        assert done.rng.state == result["after"]["rng_state"]
        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end
  end

  test "queued stacks are captured but target choices use current living enemies" do
    {state, _} = Program.run(initial(), change(1))
    assert Reactions.available(Reactions.record(state, event("q"))) == []
    queued = Reactions.record(state, event())
    {changed, _} = Program.run(queued, change(2))
    assert changed.powers["p"]["BGNoxiousFumes"].stacks == 3
    {removed, _} = Program.run(changed, change(3, :remove_power))
    removed = State.put_actor(removed, "e0", Actor.new(:enemy, 0, 100))
    [id] = Reactions.available(removed)
    {waiting, _} = Reactions.resolve(removed, id)
    assert Choices.available(waiting) == ["e1"]
    {done, _} = Choices.resolve(waiting, "e1")
    assert Poison.count(done, "e1") == 1
    assert done.powers == %{}

    dead =
      state
      |> State.put_actor("e0", Actor.new(:enemy, 0, 100))
      |> State.put_actor("e1", Actor.new(:enemy, 0, 100))

    assert Reactions.available(Reactions.record(dead, event())) == []

    assert Power.mechanics(%{NoxiousFumes.definition() | key: "renamed"}) ==
             Power.mechanics(NoxiousFumes.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(2))) == change(2)
  end

  test "draw abilities precede the post-die start window and Noxious Fumes can be ordered with Demon Form" do
    probe =
      Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(
            :card_drawn,
            Effect.gain_block("p", Quantity.as(:block, Quantity.resource("e0", :poison)))
          )
        ]
      )

    catalog = Catalog.new([probe], %{"probe" => "probe"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e0" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(draw: ["probe"]))

    {state, _} =
      Program.run(
        state,
        Program.sequence([
          change(2),
          PowerChange.new(:apply_power, "p", DemonForm.definition(), count(2)),
          Effect.apply_poison("e0", Quantity.literal(:poison, 1))
        ])
      )

    {combat, _} =
      Combat.start(
        Combat.new(state, catalog, "p", ["e0"], %{"e0" => Program.sequence([])}, hand_size: 1)
      )

    [draw_id] = Reactions.available(combat.state)
    {combat, _} = Combat.step(combat, {:reaction, draw_id})
    assert State.actor!(combat.state, "p").block == 1
    assert combat.state.die.locked
    assert length(Reactions.available(combat.state)) == 2

    for poison_first <- [true, false] do
      first =
        Enum.find(
          combat.state.reactions.pending,
          &(is_struct(&1.body, ChooseEnemy) == poison_first)
        )

      {next, _} = Combat.step(combat, {:reaction, first.id})

      next =
        if not poison_first do
          [id] = Reactions.available(next.state)
          {waiting, _} = Combat.step(next, {:reaction, id})
          waiting
        else
          next
        end

      assert Combat.legal_actions(next) == [{:choose_enemy, "e0"}]
      assert State.actor!(next.state, "p").strength == if(poison_first, do: 0, else: 2)
      preview = Combat.preview(next, {:choose_enemy, "e0"})

      {next, trace} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(next)), {:choose_enemy, "e0"})

      assert preview == %{observation: Combat.observe(next), trace: trace}

      done =
        if poison_first do
          [id] = Reactions.available(next.state)
          {settled, _} = Combat.step(next, {:reaction, id})
          settled
        else
          next
        end

      assert done.phase == :play
      assert Poison.count(done.state, "e0") == 3
      assert State.actor!(done.state, "p").strength == 2
      assert State.actor!(done.state, "p").block == 1
    end
  end
end
