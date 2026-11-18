# Deterministic RNG

Ported Python's explicit SplitMix64 stream and Fisher-Yates shuffle. Reference:
`spire_rl/game/rng.py`, frozen in `python_inventory.json`. This is implementation
parity; the board-game rulebook does not prescribe a PRNG algorithm.

`uv run python -m scripts.port_rng_fixtures` regenerates fixtures from Python.
`cd elixir && mix test test/rng_test.exs` checks 32 consecutive draws for six
seeds (including negative and overflowing integers), exact 53-bit numerators,
next states, shuffle permutations and stream consumption for five pile sizes,
and independent concurrent task reproducibility. Tests use OTP's built-in JSON
decoder (OTP 27+); no third-party runtime dependencies are required.

The engine must thread returned RNG values explicitly. No process-global random
state is used. Java seed parity, separate combat/run stream wiring, chance
visibility, and full-state replay remain outstanding.
