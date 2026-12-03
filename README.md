# Slay the Spire board-game simulator

A deterministic Elixir simulator for solo combat and campaigns across all four
characters. It provides structured mechanics, player-visible model observations,
consequence previews, and versioned worker checkpoints for replay and search.

Run the simulator checks with Elixir 1.18+ and OTP 27+. The Elixir project has
no third-party dependencies.

```sh
cd elixir
mix test
mix format --check-formatted
```

- [Elixir simulator and API](elixir/README.md)
- [Port coverage, replays, and known gaps](docs/port/README.md)
- [Catalog evidence and rule sources](docs/port/catalog/README.md)
- [Offline English localization and artwork](assets/README.md)
- [Project specification](PROJECT_SPEC.md)
