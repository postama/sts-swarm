defmodule Spire.CardCopyFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Actor,
    Card,
    CardCopy,
    CardFilter,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  defp card(mode) do
    own = Target.relative(:self)
    attack = mode in ["attack", "rebound", "ineligible", "history"]
    kind = if mode == "power", do: :power, else: if(attack, do: :attack, else: :skill)

    body =
      cond do
        mode == "ineligible" -> Program.sequence([])
        attack -> Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 3)])
        mode == "draw" -> Effect.draw(own, Quantity.literal(:count, 1))
        true -> Effect.gain_card_block(own, Quantity.literal(:block, 2))
      end

    options = if attack and mode != "ineligible", do: [target: :enemy], else: []

    options =
      cond do
        mode == "exhaust" -> options ++ [destination: :exhaust]
        mode == "rebound" -> options ++ [destination: :draw]
        mode == "ineligible" -> options ++ [copyable: false]
        mode == "history" -> options ++ [copyable: false, copyable_by_history: true]
        mode == "unreplayable" -> options ++ [replayable: false]
        true -> options
      end

    Card.new("probe", Quantity.literal(:energy, 2), kind, body, options)
  end

  def verify(name, options \\ []) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      template = card(example["mode"])
      tail = Card.new("tail", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

      parent =
        if example["parent"],
          do: Spire.Content.BoardGame.Cards.fetch!(example["parent"]),
          else: nil

      catalog =
        Catalog.new(
          [template, tail] ++ if(parent, do: [parent], else: []),
          Map.merge(
            %{"probe" => "probe", "tail" => "tail"},
            if(parent, do: %{parent.key => parent.key}, else: %{})
          )
        )

      draw = List.duplicate("tail", example["draw_size"])

      zones =
        case example["mode"] do
          "power" ->
            Zones.new(draw: draw, powers: ["probe"])

          "exhaust" ->
            Zones.new(draw: draw, exhaust: ["probe"])

          "rebound" ->
            Zones.new(draw: draw ++ ["probe"], known_top: Enum.reverse(draw ++ ["probe"]))

          _ ->
            Zones.new(draw: draw, known_top: Enum.reverse(draw), discard: ["probe"])
        end

      zones = if parent, do: %{zones | hand: [parent.key]}, else: zones

      state =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: example["energy"],
                miracles: example["miracles"],
                strength: example["strength"],
                weak: example["weak"],
                block: example["block"]
              ),
            "e" =>
              Actor.new(:enemy, example["hp"], example["hp"],
                block: example["enemy_block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", zones)

      state =
        if Keyword.get(options, :history, false) or parent,
          do: Spire.CardHistory.record(state, "p", "probe", template),
          else: state

      rule =
        if Keyword.get(options, :history, false) or parent,
          do: Spire.HistoryCopy.new("p", Quantity.literal(:energy, 2)),
          else: CardCopy.new("p", "probe", eligibility: CardFilter.history_copy_eligible())

      action = if parent, do: Spire.Action.play_card(parent.key, nil, 2), else: nil

      if parent,
        do:
          assert(
            action in Spire.CardPlay.legal_actions(state, catalog, "p") == example["allowed"]
          )

      {done, trace} =
        cond do
          parent && example["allowed"] ->
            Spire.CardPlay.play(state, catalog, "p", action)

          parent ->
            {state, []}

          true ->
            Program.run(state, rule, catalog: catalog, combat: true)
        end

      expected = example["after"]
      actor = State.actor!(done, "p")
      enemy = State.actor!(done, "e")

      assert {actor.energy, actor.miracles, actor.block, actor.weak, enemy.hp, enemy.block,
              enemy.vulnerable} ==
               {expected["energy"], expected["miracles"], expected["block"], expected["weak"],
                expected["hp"], expected["enemy_block"], expected["vulnerable"]}

      for field <- [:hand, :draw, :discard, :exhaust, :powers],
          do:
            assert(Map.fetch!(State.zones!(done, "p"), field) == expected[Atom.to_string(field)])

      assert State.zones!(done, "p").playing == []
      assert done.card_copies == %{}
      stats = TurnStats.get(done, "p")

      assert {stats.cards_played, stats.attacks_played, stats.skills_played} ==
               {expected["cards_played"], expected["attacks_played"], expected["skills_played"]}

      assert done.rng.state == expected["rng_state"]
      assert Catalog.card!(catalog, "probe") == template
      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

      preview =
        cond do
          parent && example["allowed"] ->
            Spire.CardPlay.preview(state, catalog, "p", action)

          parent ->
            %{observation: State.observe(state), trace: []}

          true ->
            Program.preview(state, rule, catalog: catalog, combat: true)
        end

      if Map.get(preview, :status) == :requires_chance do
        expected_actors = State.observe(state).actors

        expected_actors =
          if parent,
            do: put_in(expected_actors["p"].energy, State.actor!(state, "p").energy - 2),
            else: expected_actors

        assert preview.observation.actors == expected_actors
      else
        assert preview == %{observation: State.observe(done), trace: trace}
      end
    end

    length(cases)
  end
end
