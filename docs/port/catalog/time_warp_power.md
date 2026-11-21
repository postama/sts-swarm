# Time Warp Power

`Spire.Content.BoardGame.Powers.TimeWarp` registers `BGTimeWarpPower` with the
shared card-play budget and replacement-application policies. Positive stacks
are remaining card plays; each nonexempt started play spends one. Zero remains
an active gate, so the next card is blocked while the current card can finish.
Reapplication sets a new allowance rather than adding to the remaining one.
The Power has no invented maximum, automatic expiry or self-refill trigger.

Python `powers/time_warp.py` and inspected pinned `powers/BGTimeWarpPower.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` support denial at nonpositive
allowance, replacement applications and Shiv spending exemption. Java uses its
after-use callback; Python subtracts after its first printed segment or pause;
Elixir reserves through the shared card-start lifecycle. The documented
[budget timing limits](../play_budgets.md) remain applicable. Independent
printed Power/Time Eater inspection and the full encounter port remain pending.

`scripts.port_time_warp_fixtures` runs the actual Python Power through 24
sequences with 144 play attempts, varying initial amounts, reapplication
including zero and two seeds. Elixir compares legal copies, resources, piles,
remaining count, completed plays, RNG and worker exchange. Zero instances are
encoded rather than silently treated as absent. Definition renaming preserves
the typed countdown mechanics.

Native tests repeat Python's Third Eye/Weave cases at allowances 1/2: Third Eye
uses its allowance before the Scry decision; Weave is respectively discarded
or played for free before the source finishes. The zero gate persists afterward.
A full turn-cycle test reaches zero, exposes End Turn, then executes a synthetic
enemy program that explicitly reapplies an allowance of three. The following
turn can play again. This exercises the source's refresh mechanism through
ordinary enemy rule execution; it is not a claim that Time Eater is registered.

Generic tagged-card tests verify the spending exemption. Actual non-card
[Shiv token actions](../shivs.md) have separate zero-allowance coverage;
Cunning Potion actions remain unported. Copies/replays, arbitrary
mid-body budget changes and complete boss/encounter behavior require their own
coverage. Passing these checks is not evidence of learned transfer.
