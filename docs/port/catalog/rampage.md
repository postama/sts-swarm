# Rampage

Module: `Spire.Content.BoardGame.Cards.Rampage`. Uncommon Ironclad Attack,
cost 1. Hit for damage equal to the current Exhaust-pile size. The upgrade
first chooses one other hand card to Exhaust, if any, then reads that updated
pile for its hit. The played card finishes in discard and does not count
itself. Ordinary Strength and Weak/Vulnerable still apply to the hit.

The definition combines a public count resource, explicit conversion to damage,
ordinary hit and the shared chosen-card movement. It does not introduce a
Rampage-specific damage resolver or per-card growth counter.

Python `cards/rampage.py`, inspected Java `cards/BGRed/BGRampage.java` and
`actions/BGRampageAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on the live pile-size damage
and upgrade ordering. The Java action recalculates damage when it resolves,
after the queued chosen Exhaust. Java confirms cost, rarity and character;
the external `ExhaustAction` implementation has not been independently
inspected. Printed-card verification remains pending.

`scripts.port_rampage_fixtures` captures 144 actual Python scenarios and all
legal selections across variants, initial Exhaust counts 0/2/5, other-hand
sizes 0/1/2, four modifier combinations and enemy Block 0/3. Tests compare
exact damage, resources, tokens, piles, retained-copy memory, deterministic
previews and pending-state/definition exchange. Zero base damage remains an
ordinary hit, and renaming preserves the quantity relationship.

Additional tests show that the upgrade's Exhaust occurs before a lethal hit
and remains in the pile. A Dark Embrace/Sentinel sequence verifies that the
new copy increases the hit before its queued draws/Energy resolve, and a later
base Rampage reads that same updated pile. Timing follows rulebook v2.30
p.12/p.18; the interaction is an Elixir behavior check rather than Python
inline-callback parity. Printed checks, Status return-to-supply and unported
modifiers remain required final-audit work. These checks do not establish
learned count-to-damage transfer.
