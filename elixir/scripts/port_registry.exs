# Run with mix run scripts/port_registry.exs /tmp/spire-port-registry.json
alias Spire.Content.BoardGame.{Cards, Encounters, Events, Monsters, Potions, Powers, Relics}

[path] = System.argv()

registry =
  for {kind, module} <- [
        cards: Cards,
        events: Events,
        monsters: Monsters,
        potions: Potions,
        powers: Powers,
        relics: Relics
      ],
      into: %{},
      do: {kind, module.all() |> Map.keys() |> Enum.sort()}

# Resolve every baseline and generated lineup through the native encounter API.
for {key, level} <- Enum.map(Encounters.keys(), &{&1, 0}) ++ Encounters.generated_combinations() do
  Encounters.prepare(key, level, %{}, Spire.RNG.new(0))
end

for {_key, pool} <- Encounters.pools(), monster <- pool.variants, do: Monsters.fetch!(monster)

generated =
  for {key, level} <- Encounters.generated_combinations(), do: %{key: key, ascension: level}

registry =
  Map.merge(registry, %{
    encounters: Encounters.keys(),
    orbs: Enum.map(Spire.Orbs.types(), &("BG" <> String.capitalize(to_string(&1)))),
    generated_encounters: generated
  })

File.write!(path, :json.encode(registry))
