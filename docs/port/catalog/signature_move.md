# Signature Move

Module: `Spire.Content.BoardGame.Cards.SignatureMove`. Uncommon Watcher Attack,
cost 2, hit for 6 damage (8 upgraded). It is playable only when there are no
other Attacks in hand. Skills, Powers, Statuses and Curses do not block it.
The physical copy being played is excluded; any other Attack copy is checked.

Python `cards/signature_move.py` and inspected Java
`cards/BGPurple/BGSignatureMove.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree. Java's `canUse` explicitly
checks Attack type and excludes only `this`, and confirms values, cost,
upgrade, rarity and character. Independent printed verification remains
pending. The definition composes the existing kind filter with negation and
uses an ordinary hit group; no special play-legality branch is added.

The hand-Attack fixture harness captures 128 actual Python scenarios across
variants, eight hand compositions covering all five kinds, Energy 0/2, two
modifier combinations and enemy Block 0/3. Tests compare legal actions,
execution/preview rejection, exact damage, resources, piles and statuses.
They also verify state/definition exchange and renaming invariance of the
requirement and effect body.

A full-catalog interaction holds Clash and Signature Move together. Clash is
legal and Signature Move is blocked. Playing the free Clash removes the other
Attack, making either Signature Move variant legal at the same remaining
Energy; its hit and payment then resolve normally. This verifies compositional
requirements through public state changes rather than identity exceptions.
Stance modifiers and forced-play/autoplay rules still require their separate
mechanic ports and the final interaction audit. These tests do not establish
those unported behaviors or learned generalization.
