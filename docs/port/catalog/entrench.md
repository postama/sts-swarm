# Entrench

Module: `Spire.Content.BoardGame.Cards.Entrench`. Uncommon Ironclad Skill,
cost 1 in both versions. Double current Block up to 20; base Exhausts, upgraded
discards. The definition composes an ordinary Block gain with a live read of
current Block. It has no fixed bonus and needs no dedicated doubling primitive.

Python `cards/entrench.py`, inspected Java `BGRed/BGEntrench.java` and imported
English localization at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on
cost, doubling and upgrade-dependent Exhaust. Java delegates doubling to an
external `DoubleYourBlockAction`, which was not inspected. It also queues an
external `ExhaustAllEtherealAction` at end turn; that implementation was not
inspected. Elixir applies official Ethereal behavior through its shared
end-turn mechanism rather than giving Entrench a separate Ethereal-cleanup rule.
Independent printed-card verification remains pending. Localized text explicitly
states the maximum of 20, supported by official rulebook v2.30 p.24. Python's
`DOUBLE_BLOCK` multiplies without capping; fixtures retain that raw result and
classify corrected expectations explicitly.

56 actual Python plays span Block 0/1/4/10/11/19/20, both definitions, draw
restrictions and two seeds. They compare resources, piles, RNG, previews,
definition exchange and mechanics under renaming. Additional tests play Feel
No Pain, Entrench and Body Slam: doubling finishes before the base card's
cleanup-triggered Block gain, and Body Slam reads the actual resulting Block.
Gain consequences distinguish the requested current-Block amount from the
cap-limited increase. Both versions are rejected at zero Energy.

Dexterity and other passive gain modifiers remain unported. Python specifically
does not add Dexterity when doubling; future modifier work must preserve this
resource-copy arithmetic. Elixir's shared positive Block-change event also
applies to doubling, whereas Python's `DOUBLE_BLOCK` bypasses its Block-gained
callback. Interactions with unported abilities such as Juggernaut must audit
that discrepancy against official evidence rather than claiming current parity.
These checks do not establish learned numerical generalization.
