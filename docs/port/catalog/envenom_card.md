# Envenom card

`Spire.Content.BoardGame.Cards.Envenom` registers rare Silent Power cards
`BGEnvenom` and `BGEnvenom+`. The base costs three energy; the upgrade costs
two. Both apply one stack of the [Envenom Power](envenom_power.md) and retain
their physical copy in the Power zone. They do not apply Poison immediately.
Additional copies add stacks through ordinary Power application.

Python `cards/envenom.py` and pinned `cards/BGGreen/BGEnvenom.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support cost, grant, rarity and
upgrade. Fresh printed-card verification remains pending. The Power notes
record reference evidence and the Java TODO for Shiv/Cunning Potion activation;
Python and Elixir include Shiv Attacks through the shared hit path.

`scripts.port_basic_card_fixtures envenom_card` executes 16 actual Python plays
across both versions, initial Block, draw restrictions and seeds. Shared catalog
checks compare resources, zones and RNG, with previews and serialization.
Native tests reject insufficient energy, stack two physical copies and resolve
Dagger Spray's separate hit reactions after its row choice and card cleanup.
A combat replay verifies a fully blocked Shiv still queues Poison, counts as an
Attack without a card play, and that the Power remains installed next turn after
end-turn Poison HP loss. No additional engine operation or model token is used.
Multiplayer attribution and unported copy/run lifecycles remain unsupported;
these tests do not establish learned transfer.
