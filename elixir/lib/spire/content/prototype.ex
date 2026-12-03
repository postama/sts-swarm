defmodule Spire.Content.Prototype do
  @moduledoc "The frozen Python reference's starter scenario, card definitions, and optional Lucky Shield."

  alias Spire.{Actor, Card, Catalog, Combat, Effect, Power, Program, Quantity}
  alias Spire.{Relic, State, Target, Zones}

  @deck ["strike", "strike", "defend", "defend", "heavy_strike"]

  def cards do
    defend =
      Card.new(
        "defend",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 5))
      )

    [attack("strike", 1, 6), defend, attack("heavy_strike", 2, 14)]
  end

  defp attack(key, cost, amount) do
    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :attack,
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, amount)]
      ),
      target: :enemy
    )
  end

  def lucky_shield do
    owner = Target.relative(:self)
    block = Effect.gain_block(owner, Quantity.literal(:block, 3))
    Relic.new("lucky_shield", Power.new("lucky_shield", [Relic.die_trigger(owner, [1], block)]))
  end

  @doc "Returns an unstarted combat. Lucky Shield uses face one of the native shared die."
  def combat(seed, options \\ []) do
    deck =
      @deck |> Enum.with_index() |> Enum.map(fn {card, index} -> {"prototype-#{index}", card} end)

    catalog = Catalog.new(cards(), Map.new(deck))

    state =
      State.new(
        %{"player" => Actor.new(:player, 30, 30), "enemy" => Actor.new(:enemy, 30, 30)},
        seed
      )
      |> State.put_zones("player", Zones.new(draw: Enum.map(deck, &elem(&1, 0))))

    state =
      if Keyword.get(options, :lucky_shield, false) do
        Relic.install(state, "player", lucky_shield())
      else
        state
      end

    intent =
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, 7)]
      )

    Combat.new(state, catalog, "player", ["enemy"], %{"enemy" => intent}, hand_size: 3)
  end
end
