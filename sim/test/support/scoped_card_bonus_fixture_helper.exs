defmodule Spire.ScopedCardBonusFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.Dexterity

  def verify(power, name) do
    document =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for example <- document["cases"] do
      key = example["key"]
      own = Target.relative(:self)
      kind = String.to_existing_atom(example["kind"])

      body =
        if kind == :attack do
          Program.hits(own, [Target.relative(:target)], [
            Quantity.literal(:damage, 1),
            Quantity.literal(:damage, 1)
          ])
        else
          grant = Effect.gain_card_block(own, Quantity.literal(:block, 1))
          Program.sequence([grant, grant])
        end

      tags = if example["tag"] == :null, do: [], else: [String.to_existing_atom(example["tag"])]

      card =
        Card.new(key, Quantity.literal(:energy, 0), kind, body,
          tags: tags,
          contains_strike: example["contains_strike"],
          target: if(kind == :attack, do: :enemy, else: :none)
        )

      catalog = Catalog.new([card], %{key => key})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                block: example["block"],
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["enemy_block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))

      {initial, _} =
        Program.run(
          initial,
          Program.sequence([
            PowerChange.new(
              :apply_power,
              "p",
              power,
              Quantity.literal(:count, example["stacks"])
            ),
            PowerChange.new(
              :apply_power,
              "p",
              Dexterity.definition(),
              Quantity.literal(:count, example["dexterity"])
            )
          ])
        )

      action =
        if kind == :attack, do: Action.play_card(key, "e"), else: Action.play_card(key)

      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      after_state = example["after"]

      assert {State.actor!(done, "e").hp, State.actor!(done, "e").block,
              State.actor!(done, "e").vulnerable} ==
               {after_state["hp"], after_state["enemy_block"], after_state["vulnerable"]}

      assert State.actor!(done, "p").block == after_state["block"]
      assert State.actor!(done, "p").weak == after_state["weak"]
      assert State.actor!(done, "p").energy == after_state["energy"]
      assert State.zones!(done, "p").discard == after_state["discard"]
      assert done.rng.state == after_state["rng_state"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end

    length(document["cases"])
  end
end
