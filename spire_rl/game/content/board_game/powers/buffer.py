"""Buffer; source: powers/BGBufferPower.java.

The printed card prevents the next HP loss. The mod's callback only handles
attacks; this definition follows the board-game text for direct HP loss too.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition(
    "BoardGame:BGBufferPower", (),
    prevent_hp_loss=True, exhaust_source_on_depletion=True,
)
