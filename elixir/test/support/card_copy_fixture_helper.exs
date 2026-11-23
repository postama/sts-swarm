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
      catalog = Catalog.new([template, tail], %{"probe" => "probe", "tail" => "tail"})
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
        if Keyword.get(options, :history, false),
          do: Spire.CardHistory.record(state, "p", "probe", template),
          else: state

      rule =
        if Keyword.get(options, :history, false),
          do: Spire.HistoryCopy.new("p", Quantity.literal(:energy, 2)),
          else: CardCopy.new("p", "probe", eligibility: CardFilter.history_copy_eligible())

      {done, trace} = Program.run(state, rule, catalog: catalog, combat: true)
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
      preview = Program.preview(state, rule, catalog: catalog, combat: true)

      if Map.get(preview, :status) == :requires_chance do
        assert preview.observation.actors == State.observe(state).actors
      else
        assert preview == %{observation: State.observe(done), trace: trace}
      end
    end

    length(cases)
  end
end
