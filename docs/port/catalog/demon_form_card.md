# Demon Form card

Module: `Spire.Content.BoardGame.Cards.DemonForm`. Rare Ironclad Power,
cost 3 (2 upgraded). Both apply one stack of Demon Form. Playing the card
grants no immediate Strength; its first opportunity to trigger is the next
Player Turn. Physical copies remain in Powers across turns.

Python `cards/demon_form.py` and inspected Java `cards/BGRed/BGDemonForm.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, upgrade and
applied amount. Java supplies kind/rarity/character and delegates to external
`DemonFormPower`; that external implementation was not inspected. Independent
printed-card checks remain pending. See [Power evidence](demon_form_power.md)
for official timing/cap sources and the intentional correction to Python's
pre-draw gain.

16 actual Python plays verify payment, physical placement and no immediate
Strength gain. Further tests play the Power, wait through two complete turn
transitions, resolve its start-window reaction and play Twin Strike each turn.
Both hits use the newly gained Strength. Starting Strength 0/7/8 covers growth
and cap behavior; pending states round-trip through the combat codec. An
affordability test upgrades a physical copy to make it playable at 2 Energy
without changing its one-stack ability. The standard harness verifies previews,
definitions and invariance under renaming. Full replay parity, end-of-combat
cleanup and unported modifiers remain outside coverage; no learning is tested.
