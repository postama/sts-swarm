# Physical card attachments

`CardAttachment` associates one physical card with an enemy and a structured
defeat-triggered Power definition. The uniqueness policy is combat-wide per
definition. The user clarified that Corpse Explosion has one attachment because
it is tied to the single physical card, and that Omniscience leaves that card
attached despite its ordinary forced-Exhaust cleanup. Official v2.30 p.18 says
repeated Corpse Explosion produces only one death effect; p.19 requires copies
to resolve before the original.

Copied text follows the ordinary copy/source relationship to reserve the
physical source. It does not move a transient copy into a permanent marker or
create another attachment. The physical original stays in `playing` while its
text is resolving, then enters `Zones.attached` at completion. A repeated
application keeps the existing target and amount. The one live marker stores
typed damage, owner, target, definition and phase, and installs one derived
defeat ability. IDs group instances; no card or Power name dispatches behavior.

The defeat ability runs its structured body and then discards the physical
card. The release continuation survives victory during row damage. If a copy's
defeat ability releases a still-resolving physical original, the original stays
aside until it finishes, and a spent reservation prevents its remaining text
from creating a second marker. Final victory automatically releases a defeated
enemy's attachment without requiring a post-combat action. Discard is therefore
not dependent on a remaining living target.

Native discard timing follows the attached ability's printed damage-then-discard
text and v2.30 p.12's deferred card abilities. Python returns the attached card
to discard immediately on defeat, before the killing card's cleanup. The
parameterized source fixtures retain that raw order beside the native order
(killing card first, attachment after its ability). This is an intentional
timing correction, not raw pile-order parity.

Attachments are a distinct public owned-card zone and observable relationship.
Worker exchange includes reserved/attached/released phases and the exact
derived ability. Validation rejects missing physical cards, conflicting IDs or
definitions, and mismatched installed abilities. The shared development Codec
versions remain unchanged. Surrounding Monster/revival/Run systems are not
introduced by this mechanic.

`attachment_fixtures(parent_cards=...)` in the existing enemy-area generator
executes the real source attachment effect, defeat Power and killing card.
Its 128 generic cases cover six/ten damage, two row arrangements, either marked
enemy, optional Boss, defeated-target cleanup, Block, status modifiers, neighbor
survival and seed. Native checks additionally cover copy/source identity,
combat-wide uniqueness, Omniscience-style cleanup, defeat between plays,
terminal release, worker round trips and malformed ability metadata. Named
Corpse Explosion content is registered in a separate entity commit. Its own
128 source cases additionally verify both Poison amounts, two-Energy payment
and card/Power registration. Native named-card tests cover Burst assigning
independent Poison targets while sharing one marker, Poison-caused defeat,
actual Omniscience keeping the physical card attached, and Sadistic Nature
defeating the first copied target before the original resumes without creating
a second marker. The card's base six and upgraded ten damage values remain
Python-derived pending a fresh printed numerical check.

## Marked Boss ambiguity

The official rulebook treats Bosses as being in every row. Corpse Explosion's
text refers to the marked enemy's row without explicitly describing this case.
Python uses the Boss's nominal stored row when it is the marked target; native
row selection currently preserves that source convention. Whether a marked
Boss's death should affect every row or one chosen row has been raised for
clarification. The fixtures verify a Boss affected as a neighbor of a marked
ordinary enemy; they do not establish an official marked-Boss ruling. This
limitation remains explicit rather than treating source parity as proof.

```sh
python -m scripts.port_enemy_area_fixtures --attachments
python -m scripts.port_enemy_area_fixtures --card corpse_explosion
cd elixir
mix test test/card_attachment_test.exs
```
