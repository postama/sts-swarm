# Whirlwind

`Spire.Content.BoardGame.Cards.Whirlwind` registers uncommon Ironclad X-cost
Attacks `BGWhirlwind` and `BGWhirlwind+`. Choose one occupied enemy row after
paying X. Deal one damage per hit to its living members and the Boss once per
wave, X times; the upgrade adds one wave. All waves share one hit group, so
Weak/Vulnerable are consumed once. Dead members receive no later hits, and
survivors in other rows do not become replacement targets.

The definition composes explicit X cost, a captured Energy-to-count conversion,
an upgrade count bonus, scoped row selection and ordinary area hit groups.
At base X zero the player still selects a row. That Attack consumes Weak and
the selected row/Boss Vulnerable once without damage or hit events. It cannot
activate Envenom. X is captured before payment and remains unchanged while
waiting for the row, even if the actor's Energy later changes.

Python `cards/whirlwind.py` and the repository's printed-rule discrepancy record
support chosen-row targeting. Pinned `cards/BGRed/BGWhirlwind.java` and
`actions/BGWhirlwindAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support X/upgraded wave counts and
the zero-hit token path, but apply damage across every row. Elixir preserves
the recorded printed-row correction and the official area/Boss rules. Fresh
printed-card verification remains pending. Full Python replays confirm its
zero-X path does select a row and clean up statuses; no correction to Python
is claimed for that behavior.

`scripts.port_whirlwind_fixtures` executes 96 actual Python X plays and all 288
row outcomes across both versions, zero/two Energy, modifiers/cancellation,
Block and seeds. Tests compare legal payments, candidates, per-enemy HP/Block/
Vulnerable, Weak, payment, final discard and RNG. Pending choices serialize and
deterministic previews equal execution. Native checks verify captured zero X
after an Energy change, no fake hit reactions, selected-row token cleanup and
early member death while later waves hit the Boss once. Renaming preserves
mechanics. Miracles, X bonuses, overridden costs, copies and full reactive
defense rules remain separate ports; these checks do not establish learned
transfer or full-port completion.
