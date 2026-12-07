defmodule SpireSwarm.Rollout do
  @moduledoc "Deterministic solo board-game campaign setup shared by native and browser workers."

  alias Spire.{Actor, Catalog, RNG, Run, RunItems, State}
  alias Spire.Content.BoardGame.{Cards, Maps}

  @player "player"
  @characters {:ironclad, :silent, :defect, :watcher}

  def campaign_case(seed, ascension \\ 0, character \\ "all") do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {policy_seed, _} = RNG.next53(rng)
    character = campaign_character(seed, character)
    %{"cards" => cards, "max_hp" => hp} = SpireML.Character.combat_starter(to_string(character))
    run = setup_run(deck(cards), scenario_seed, engine_seed, ascension, character, hp)
    {run, RNG.new(policy_seed)}
  end

  defp campaign_character(seed, "all"), do: elem(@characters, rem(seed, tuple_size(@characters)))

  for character <- Tuple.to_list(@characters) do
    defp campaign_character(_seed, unquote(Atom.to_string(character))), do: unquote(character)
  end

  defp deck(keys) do
    catalog = Cards.all()
    base = keys |> Enum.uniq() |> Enum.map(&Map.fetch!(catalog, &1))
    definitions = Enum.uniq_by(base ++ Enum.flat_map(base, &List.wrap(&1.upgrade)), & &1.key)
    copies = Enum.with_index(keys, fn key, index -> {"starting/#{index}", key} end)

    {Catalog.new(definitions, Map.new(copies)), Enum.map(copies, &elem(&1, 0))}
  end

  defp setup_run({catalog, deck}, scenario_seed, engine_seed, ascension, character, hp) do
    items = RunItems.new(player_state(engine_seed, hp), @player, catalog, deck)

    Run.board_game(items, Maps.generate(scenario_seed), character,
      seed: engine_seed,
      ascension: ascension
    )
  end

  defp player_state(seed, hp), do: State.new(%{@player => Actor.new(:player, hp, hp)}, seed)
end
