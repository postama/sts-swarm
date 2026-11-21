# Meditate

`Spire.Content.BoardGame.Cards.Meditate` defines the base and upgrade as cost-1
Watcher uncommon Skills. Recover one / two selected discard copies to hand,
grant those copies temporary Retain, enter Calm, then apply Conclusion to deny
further card plays this turn. Recovery is an exact count clamped to the
available pile; an empty pile still permits Calm and Conclusion. Meditate stays
in the playing zone until its choices and printed body finish, so it cannot
recover itself. The played copy then enters discard normally.

The definition composes chosen-card movement, the shared per-copy Retain grant,
stance change and Power application. Recovery produces no draw fact. Retain
does not change the recovered definition or set retained-last-turn memory at
recovery time. The temporary grant clears at discard completion; actual
survivors gain memory and become ordinary playable hand copies next turn.
Conclusion does not suppress already-queued stance reactions or auto-end the
turn. Calm entry from Calm records no transition and grants no exit Energy.

## Evidence

Python `cards/meditate.py`, imported localization and inspected pinned
`cards/BGPurple/BGMeditate.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, recovery counts,
Calm entry and the Conclusion restriction. Java marks the card an uncommon
Skill, matching Python's inferred Skill kind. Java delegates recovery to the
external `MeditateAction`, which has not been inspected. Exact clamped recovery,
source order and temporary Retain lifetime follow Python's implemented rules.
Independent printed-card inspection remains pending; agreement between these
references is not official verification.

`scripts.port_meditate_fixtures` captures 144 actual Python scenarios and 156
legal play/selection results across both variants, discard sizes 0–3, all
stances, Energy 0/1/6 and two seeds. Elixir verifies affordability, every legal
selection, source ordering, resources, piles, retained memory, grants,
stance-change history, restriction, RNG and worker checkpoints. During a
pending recovery, payment has occurred but Calm and Conclusion have not.
Focused tests verify printed order, no draw trigger, Skill facts, unavailable
self-recovery, preserved numeric/mechanical structure and name independence.

A full combat test recovers two ordinary copies from Wrath, enters Calm and
resolves Mental Fortress despite Conclusion. Its Block absorbs one of the
enemy's two damage. Recovered cards survive discard, receive the full next-turn
draw in addition to those survivors, and become playable after Conclusion
expires. At the following end turn they are ordinary discard candidates:
last-turn memory does not grant Retain.

Temporary Retain/Ethereal priority remains explicitly Python-derived; see
[Retain grants](../retain_grants.md). Conclusion's Java/Python expiry difference
is recorded in [its Power note](conclusion_power.md). Those limitations,
forced/automatic plays, multiplayer and the unported chosen end-turn Retain
mechanics are not resolved by this card conversion.
