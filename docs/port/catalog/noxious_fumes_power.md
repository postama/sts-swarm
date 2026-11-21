# Noxious Fumes Power

`Spire.Content.BoardGame.Powers.NoxiousFumes` registers `BGNoxiousFumes`, the
single-target version. At the owner's ordinary turn-start window, choose a
living enemy and apply one Poison per stack. Applications add stacks without a
reference cap. A queued ability captures its stack amount, but chooses from
the current living targets when resolved. Removing the Power stops future
triggers while leaving queued snapshots intact.

The definition composes an owner-scoped turn-start trigger, living-enemy guard,
enemy choice, typed stack conversion and the ordinary Poison application.
Shared capacity is enforced by that application; no source key selects rules.
Renaming preserves the mechanics tree.

Python `powers/noxious_fumes.py` and pinned `powers/BGNoxiousFumesPower.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the targeted stack-scaled
gain. Java uses `atStartOfTurnPostDraw` and contains a TODO about allowing the
player to delay its application for other abilities. Elixir uses the shared
post-draw, post-die selectable start window, following official rulebook v2.30
p.12. Fresh printed-card verification remains pending.

`scripts.port_noxious_fumes_fixtures` executes 24 actual Python callbacks and
all 48 legal enemy choices across stack amounts, target/other Poison near the
shared cap and seeds. Tests compare target sets, Poison, HP, persistent stacks
and RNG with exact previews and worker-state round trips. These are callback
resource comparisons, not a claim of full Python turn-timing parity.

Native checks cover owner scope, additive stacking, removal, captured quantities,
fresh target sets after a death, no capture without living enemies and strict
rule exchange. A scheduler case verifies that a draw ability reads the old
Poison count, the die is locked before ordinary start abilities, and Noxious
Fumes may be ordered before or after Demon Form. Its target decision suspends
other actions until complete.

The [upgraded chosen-row Power](noxious_fumes_area_power.md) has a separate port;
the playable [base/upgrade card has separate lifecycle evidence](noxious_fumes_card.md).
Shared [area allocation under scarce tokens](../area_poison.md) is
now available; multiplayer component sharing,
reactive prevention and copy/replay behavior remain separate work. These
correctness checks do not establish learned transfer or full-port completion.
