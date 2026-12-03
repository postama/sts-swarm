defmodule Spire.Neow do
  @moduledoc "Neow's starting reward and one physical three-option blessing."
  alias Spire.{RNG, RunEvent, RunEventDefinition}
  import RunEventDefinition, only: [new: 2, option: 3, rule: 2]

  @blessings [
    "-= -t DX",
    "-u -r DX",
    "-u -? CX",
    "-= -r D!",
    "-u -P C!",
    "-5 -? G!",
    "-= -? G%",
    "-u -5 C%",
    "-P -c G%",
    "-r -t D%",
    "-= -u GR",
    "-t -5 GR",
    "-? -c DR",
    "-? -t CU",
    "-r -5 GU",
    "-u -P DU",
    "-= -P CT",
    "-r -t 3T",
    "-t -5 C)",
    "-r -P CW"
  ]

  @doc "The six colorless-card blessings are available with the colorless pack."
  def pool(true), do: @blessings
  def pool(false), do: Enum.reject(@blessings, &String.contains?(&1, ["=", ")"]))

  def draw(items, rng, colorless_unlocked) do
    {value, rng} = RNG.random(rng)
    cards = pool(colorless_unlocked)
    card = Enum.fetch!(cards, trunc(value * length(cards)))
    RunEvent.reveal(definition(card), items, rng)
  end

  def definition(card) do
    options =
      card
      |> String.split()
      |> Enum.with_index(1)
      |> Enum.map(fn {<<cost, reward>>, index} ->
        {before, after_reward} = cost(cost)
        settings = if cost == ?G, do: [min_gold: 3], else: []
        option(Integer.to_string(index), before ++ reward(reward) ++ after_reward, settings)
      end)

    new("neow", options)
  end

  defp cost(?-), do: {[], []}
  defp cost(?D), do: {[rule(:lose_hp, 2)], []}
  defp cost(?3), do: {[rule(:lose_hp, 3)], []}
  defp cost(?G), do: {[rule(:lose_gold, 3)], []}
  defp cost(?C), do: {[], [rule(:gain_curses, 1)]}

  defp reward(?4), do: [rule(:gain_gold, 4)]
  defp reward(?8), do: [rule(:gain_gold, 8)]
  defp reward(?C), do: [rule(:gain_normal, 2)]
  defp reward(?V), do: [rule(:normal_packs, 2)]
  defp reward(?=), do: [rule(:colorless_packs, 1)]
  defp reward(?t), do: [rule(:transform_cards, 1)]
  defp reward(?X), do: [rule(:gain_gold, 10)]
  defp reward(?u), do: [rule(:upgrade_cards, 1)]
  defp reward(?r), do: [rule(:remove_cards, 1)]
  defp reward(??), do: [rule(:gain_rare, 1)]
  defp reward(?P), do: [rule(:gain_potions, 3)]
  defp reward(?!), do: [rule(:rare_offer, 3)]
  defp reward(?5), do: [rule(:gain_gold, 5)]
  defp reward(?%), do: [rule(:gain_relic, 1)]
  defp reward(?c), do: [rule(:normal_packs, 1)]
  defp reward(?R), do: [rule(:remove_cards, 2)]
  defp reward(?T), do: [rule(:transform_cards, 2)]
  defp reward(?U), do: [rule(:random_upgrade, 2)]
  defp reward(?)), do: [rule(:colorless_packs, 2)]
  defp reward(?+), do: [rule(:gain_colorless, 2)]
  defp reward(?W), do: [rule(:normal_packs, 1), rule(:gain_gold, 5)]
end
