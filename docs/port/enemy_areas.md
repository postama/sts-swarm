# Shared enemy area effects and hit groups

Authority: official rulebook v2.30 p.14 states that a row effect affects enemies
in that row and the Boss, if present. It also specifies shared multi-hit
modifiers and once-per-group Weak/Vulnerable consumption. Pages 12/13 define
delayed abilities and immediate combat termination; p.24 supplies status caps.
The Python `_resolve` row/all-enemy branches are the implementation reference,
not the authority for corrections.

`EnemySelection.all/0` and `EnemySelection.row/1` describe target sets without
embedding current members or dispatching on content names. A row selector has
a concrete or definition-relative enemy anchor. It queries that enemy's row
metadata, so a dead anchor can still identify a row at the execution layer;
this does not make a dead enemy a legal card target. A living Boss is included
once even if assigned another row. Dead enemies and players are excluded.
Selection mechanics remain visible beside typed effect amounts.

`EnemyEffect` wraps ordinary non-hit resource effects over such a set. It
supports damage, direct HP loss, healing, Block, Strength, Weak and Vulnerable
operations through the existing typed constructors and atomic resolver. It
captures target members and the shared amount once on entry. Per-member
resource arithmetic and consequences are the ordinary resolver's, including
Block absorption, caps and defeat token cleanup. Resource consequences from
one area effect enter one reaction window after all members change; the caller
may choose among simultaneous abilities. Draw, random rolls and Energy payment
are not enemy resource area operations. No reaction resolves inside the area
effect. An empty or ineffective batch emits no facts or timing-window advance.

`Program.hits/4` also accepts an enemy selection instead of an explicit actor
list. Its existing hit resolver captures members at group entry, snapshots
modifiers and amounts, keeps every declared hit on those members, skips defeated
targets, and consumes Weak/Vulnerable once for the group. The extension does
not turn non-hit damage into an Attack or duplicate modifier arithmetic.
Existing explicit target lists remain supported. Subsequent printed operations
stop on terminal victory through the existing program boundary.

Both paths compose with sequences, conditions, repeats, typed snapshots,
definition-relative bindings, event amounts and saved continuations. Exact
previews execute the same rules and expose the same public consequences.
Selectors inspect only public actor/layout data, never draw order or RNG.
Sorted member storage keeps results reproducible. Non-hit area reactions share
one window. Area hits also group simultaneous damage facts and hit facts across
targets for each declared hit, preserving successive hit order without making
member storage order choose reaction resolution order.

576 actual Python generic card plays compare row/all-enemy Vulnerable and
two-hit Attacks across three layouts, Boss absent/present, defeated members,
status/modifier cases and two seeds. Fixtures preserve raw Python Vulnerable
and separately apply official cap/dead-token corrections. They compare legal
plays, resources, zones, RNG, preview/execution agreement and state exchange.
They do not claim complete triggered-ability or player-visible observation
parity with Python. Additional tests cover simultaneous reactions evaluated
after all targets change, captured numerical inputs, terminal stopping,
8 Strength plus Wrath, per-target Vulnerable, row binding through cards,
event-bound queued rules, snapshots and strict malformed-rule rejection.

Rule schema 17, trigger 18, card/catalog 21, enemy-pattern 16 and state 30
carry the new grammar and reject older versions. Combat schema 4 retains its
payload shape and embeds the versioned state and catalog. Die-control schema 4
carries the expanded actor-binding grammar. No catalog entry was converted by
the area mechanic commit. [Enemy/row choices](enemy_choices.md) now provide
conditional target decisions. Encounter setup, summons and full enemy ordering remain required
port work. These tests establish execution and representation consistency,
not learned transfer.
