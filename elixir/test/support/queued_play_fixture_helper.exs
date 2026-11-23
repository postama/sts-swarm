defmodule Spire.QueuedPlayFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardCost,
    CardPlay,
    Catalog,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  defp probe("dazed"), do: Spire.Content.BoardGame.Cards.Dazed.base()

  defp probe(kind) do
    own = Target.relative(:self)

    type =
      case kind do
        "attack" -> :attack
        "power" -> :power
        "status" -> :status
        "curse" -> :curse
        _ -> :skill
      end

    body =
      case kind do
        "attack" ->
          Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 3)])

        value when value in ["skill", "power"] ->
          Effect.gain_card_block(own, Quantity.literal(:block, 2))

        "x" ->
          Effect.gain_card_block(own, Quantity.as(:block, Quantity.played_card(:x_energy)))

        _ ->
          Program.sequence([])
      end

    cost =
      if kind == "x",
        do: CardCost.x(),
        else: Quantity.literal(:energy, if(kind in ["attack", "skill", "power"], do: 2, else: 0))

    options = [playable: kind not in ["status", "curse"]]
    options = if kind == "attack", do: options ++ [target: :enemy], else: options

    options =
      if kind == "condition",
        do:
          options ++
            [
              play_condition:
                Condition.compare(
                  :eq,
                  Quantity.resource(own, :draw_count),
                  Quantity.literal(:count, 0)
                )
            ],
        else: options

    Card.new("probe", cost, type, body, options)
  end

  def verify(name, module \\ nil, power \\ nil, options \\ []) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      child = probe(example["kind"])
      tail = Card.new("tail", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      parents = if module, do: module.definitions(), else: []
      definitions = parents ++ [child, tail]
      local = Keyword.get(options, :local_definitions, false)

      catalog =
        if local,
          do: Catalog.new([], %{}),
          else: Catalog.new(definitions, Map.new(definitions, &{&1.key, &1.key}))

      draw = if example["source"] == "draw", do: ["tail", child.key], else: []
      discard = if example["source"] == "shuffle", do: [child.key], else: []
      hand = if example["parent"] == :null, do: [], else: [example["parent"]]

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"], strength: 2, weak: 1),
            "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: hand,
            draw: draw,
            discard: discard,
            known_top: Enum.reverse(draw),
            draw_blocked: example["blocked"]
          )
        )

      initial =
        if local do
          Enum.reduce(definitions, initial, fn card, state ->
            Catalog.put_instance(state, catalog, card.key, card)
          end)
        else
          initial
        end

      initial =
        if power do
          elem(
            Spire.PowerChange.resolve(
              initial,
              Spire.PowerChange.new(
                :apply_power,
                "p",
                power,
                Quantity.literal(:count, example["stacks"])
              )
            ),
            0
          )
        else
          initial
        end

      cleanup = if example["exhaust_after_play"], do: :exhaust_unless_power, else: :normal
      rule = Autoplay.draw_one("p", cleanup: cleanup)
      action = if module, do: Action.play_card(example["parent"]), else: nil

      if module,
        do: assert(action in CardPlay.legal_actions(initial, catalog, "p") == example["played"])

      {done, trace} =
        cond do
          not example["played"] ->
            {initial, []}

          power ->
            Spire.ActivePower.activate(initial, "p", power.key, catalog: catalog, combat: true)

          module ->
            CardPlay.play(initial, catalog, "p", action)

          true ->
            Program.run(initial, rule, catalog: catalog, combat: true)
        end

      expected = example["after"]
      actor = State.actor!(done, "p")
      enemy = State.actor!(done, "e")

      assert {actor.energy, actor.block, actor.weak, enemy.hp, enemy.vulnerable} ==
               {expected["energy"], expected["block"], expected["weak"], expected["enemy_hp"],
                expected["vulnerable"]}

      zones = State.zones!(done, "p")

      for field <- [:hand, :draw, :discard, :exhaust, :powers, :supply],
          do: assert(Map.fetch!(zones, field) == expected[Atom.to_string(field)])

      assert zones.playing == []
      stats = TurnStats.get(done, "p")

      assert {stats.cards_played, stats.attacks_played} ==
               {expected["cards_played"], expected["attacks_played"]}

      assert done.rng.state == expected["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

      if power do
        assert Spire.ActivePower.remaining(done, "p", power.key) == 0

        assert power.key in Spire.ActivePower.available(done, "p") ==
                 example["activation_available_after"]
      end

      if example["played"] do
        preview =
          cond do
            power ->
              case Spire.ActivePower.preview_transition(initial, "p", power.key,
                     catalog: catalog,
                     combat: true
                   ) do
                {next, trace} ->
                  %{observation: State.observe(next), trace: trace}

                {:chance, next, trace, blocked} ->
                  %{
                    status: :requires_chance,
                    observation: State.observe(next),
                    trace: trace,
                    blocked_effect: blocked
                  }
              end

            module ->
              CardPlay.preview(initial, catalog, "p", action)

            true ->
              Program.preview(initial, rule, catalog: catalog, combat: true)
          end

        if Map.get(preview, :status) == :requires_chance do
          refute Map.has_key?(preview.observation, :rng)
          refute Map.has_key?(preview.observation.zones["p"], :draw)

          unless power do
            assert preview.observation.actors ==
                     State.observe(initial).actors
                     |> Map.update!("p", &Map.put(&1, :energy, actor.energy))
          end
        else
          assert preview == %{observation: State.observe(done), trace: trace}
        end
      end
    end

    length(cases)
  end
end
