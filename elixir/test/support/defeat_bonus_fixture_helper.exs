defmodule Spire.DefeatBonusFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Condition,
    DefeatBonus,
    Effect,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  def verify(name, module \\ nil) do
    own = Target.relative(:self)
    target = Target.relative(:target)
    benefit = Effect.gain_strength(own, Quantity.literal(:strength, 1))

    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      eligible = if example["eligible"], do: Condition.all([]), else: Condition.any([])

      body =
        DefeatBonus.new(own, target, Quantity.literal(:damage, 3), benefit, condition: eligible)

      probe =
        Card.new("probe", Quantity.literal(:energy, 1), :attack, body,
          target: :enemy,
          destination: :exhaust
        )

      definitions = if module, do: module.definitions(), else: [probe]

      actors = %{
        "p" =>
          Actor.new(:player, 10, 10,
            energy: 3,
            strength: example["strength"],
            weak: example["weak"]
          ),
        "e" =>
          Actor.new(:enemy, example["hp"], 100,
            block: example["block"],
            weak: 1,
            vulnerable: example["vulnerable"]
          )
      }

      actors =
        if example["spare"],
          do: Map.put(actors, "spare", Actor.new(:enemy, 100, 100)),
          else: actors

      key = example["key"]
      catalog = Catalog.new(definitions, %{key => key})
      state = State.new(actors, example["seed"]) |> State.put_zones("p", Zones.new(hand: [key]))
      action = Action.play_card(key, "e")
      assert action in CardPlay.legal_actions(state, catalog, "p")
      {done, trace} = CardPlay.play(state, catalog, "p", action)
      expected = example["after"]
      enemy = State.actor!(done, "e")
      player = State.actor!(done, "p")

      assert {enemy.hp, enemy.block, enemy.weak, enemy.vulnerable} ==
               {expected["hp"], expected["block"], expected["enemy_weak"], expected["vulnerable"]}

      assert {player.strength, player.weak, player.energy} ==
               {expected["strength"], expected["weak"], expected["energy"]}

      assert State.outcome(done) == :won == expected["won"]
      if example["spare"], do: assert(State.actor!(done, "spare").hp == 100)
      zones = State.zones!(done, "p")

      assert {zones.hand, zones.discard, zones.exhaust, zones.playing} ==
               {expected["hand"], expected["discard"], expected["exhaust"], []}

      assert TurnStats.get(done, "p").cards_played == 1
      assert TurnStats.get(done, "p").attacks_played == 1
      assert done.rng.state == expected["rng_state"]

      assert CardPlay.preview(state, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
      card = Enum.find(definitions, &(&1.key == key))
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end

    length(cases)
  end
end
