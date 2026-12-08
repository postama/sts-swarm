defmodule Spire.SearchPlayFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardCost,
    CardFilter,
    CardPlay,
    CardRef,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    Shuffle,
    State,
    Target,
    TurnStats,
    Zones
  }

  def rule(owner) do
    one = Quantity.literal(:count, 1)

    body =
      Autoplay.new(owner, CardRef.relative(:chosen), :draw,
        copies: 1,
        cleanup: :exhaust_after_play,
        on_skip: :discard
      )

    ChooseCards.new(owner, :draw, one, one, body,
      filter: CardFilter.replay_eligible(),
      after_selection: Shuffle.new(owner)
    )
  end

  def verify(name, module \\ nil) do
    fixtures =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for ex <- fixtures["cases"] do
      own = Target.relative(:self)
      attack = ex["mode"] in ["attack", "rebound", "ineligible"]

      body =
        cond do
          ex["mode"] in ["unplayable", "ineligible"] ->
            Program.sequence([])

          attack ->
            Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 3)])

          ex["mode"] == "x" ->
            Effect.gain_card_block(own, Quantity.as(:block, Quantity.played_card(:x_energy)))

          true ->
            Effect.gain_card_block(own, Quantity.literal(:block, 2))
        end

      condition =
        if ex["mode"] == "condition",
          do:
            Condition.compare(
              :eq,
              Quantity.resource(own, :draw_count),
              Quantity.literal(:count, 0)
            ),
          else: Condition.all([])

      cost = if ex["mode"] == "x", do: CardCost.x(), else: Quantity.literal(:energy, 2)

      destination =
        cond do
          ex["mode"] == "exhaust" -> :exhaust
          ex["mode"] == "rebound" -> :draw
          ex["mode"] == "power" -> :powers
          true -> :discard
        end

      card =
        Card.new(
          "probe",
          cost,
          if(attack, do: :attack, else: if(ex["mode"] == "power", do: :power, else: :skill)),
          body,
          target: if(attack, do: :enemy, else: :none),
          destination: destination,
          play_condition: condition,
          playable: ex["mode"] != "unplayable",
          copyable: ex["mode"] != "ineligible"
        )

      tail =
        Card.new("tail", Quantity.literal(:energy, 0), :status, Program.sequence([]),
          playable: false
        )

      tails = for i <- 0..(ex["draw_size"] - 1)//1, ex["draw_size"] > 0, do: "tail-#{i}"

      parent =
        if module, do: Enum.find(module.definitions(), &(&1.key == ex["parent"])), else: nil

      definitions = [card, tail] ++ if(module, do: module.definitions(), else: [])
      copies = Map.new(tails, &{&1, tail.key}) |> Map.put("probe", card.key)
      copies = if parent, do: Map.put(copies, parent.key, parent.key), else: copies
      catalog = Catalog.new(definitions, copies)

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: ex["energy"],
                block: ex["block"],
                strength: ex["strength"],
                weak: ex["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100, block: ex["enemy_block"], vulnerable: ex["vulnerable"])
          },
          ex["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(hand: if(parent, do: [parent.key], else: []), draw: tails ++ ["probe"])
        )

      action = if parent, do: Action.play_card(parent.key), else: nil

      if parent,
        do: assert(action in CardPlay.legal_actions(initial, catalog, "p") == ex["played"])

      {waiting, _} =
        cond do
          parent && ex["played"] -> CardPlay.play(initial, catalog, "p", action)
          parent -> {initial, []}
          true -> Program.run(initial, rule("p"), catalog: catalog, combat: true)
        end

      assert not is_nil(waiting.pending_choice) == ex["selected"]

      done =
        if ex["selected"] do
          assert Choices.available(waiting) == [["probe"]]

          {done, trace} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["probe"],
              combat: true
            )

          preview = Choices.preview(waiting, ["probe"], combat: true)

          if Map.get(preview, :status) == :requires_chance,
            do: assert(preview.blocked_effect.op == :shuffle_draw_pile),
            else: assert(preview == %{observation: State.observe(done), trace: trace})

          done
        else
          waiting
        end

      expected = ex["after"]
      p = State.actor!(done, "p")
      e = State.actor!(done, "e")

      assert {p.energy, p.block, p.weak, e.hp, e.block, e.vulnerable} ==
               {expected["energy"], expected["block"], expected["weak"], expected["hp"],
                expected["enemy_block"], expected["vulnerable"]}

      zones = State.zones!(done, "p")

      assert {zones.hand, zones.draw, zones.discard, zones.exhaust, zones.playing} ==
               {expected["hand"], expected["draw"], expected["discard"], expected["exhaust"], []}

      assert TurnStats.get(done, "p").cards_played == expected["cards_played"]
      assert TurnStats.get(done, "p").attacks_played == expected["attacks_played"]
      assert done.rng.state == expected["rng_state"]
      assert done.card_copies == %{}
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    length(fixtures["cases"])
  end
end
