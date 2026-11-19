# Direct HP loss

Authority: official rulebook v2.30 pp.18 and 24 explicitly distinguish damage
from "Lose X HP": Block does not prevent HP loss. Page 13 defines death at zero.
Elixir uses a separate `lose_hp` operation with HP units, bounded actual loss,
no Block consumption, and an immediate defeat indicator. It is shared across
participant roles; event and enemy-specific integrations remain pending.

Python reference: `_lose_player_hp` and `_resolve`'s `LOSE_HP` branch. Base
arithmetic agrees; prevention powers, per-turn budgets, fatal automatic potions,
death cleanup and resulting triggers are not yet ported. Tests exercise both
roles, zero/partial/lethal/overkill loss with and without Block and prove the
representation distinguishes HP loss from damage.
