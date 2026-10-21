"""Default physical Card Reward for non-Boss combat rooms.

The pinned mod's dungeons/AbstractBGDungeon.java leaves the base combat
Card Reward in setupItemReward and suppresses it only in MonsterRoomBoss.
The board-game rulebook v2.30 pages 8 and 13 define the icon and timing.
"""

from dataclasses import dataclass

from .definitions import Effect, EffectType, RoomKind, Target


@dataclass(frozen=True, slots=True)
class CombatCardRewardRule:
    room_kinds: tuple[RoomKind, ...]
    effect: Effect


DEFAULT_COMBAT_CARD_REWARD = CombatCardRewardRule(
    (RoomKind.COMBAT, RoomKind.ELITE),
    Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1, Target.SELF))
