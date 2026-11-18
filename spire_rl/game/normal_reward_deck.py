"""Physical common/uncommon reward decks from AbstractBGDungeon.initializeCardPools.

Each Common has two physical copies, each Uncommon one, and each character's
deck contains two Golden Tickets that draw from its Rare deck. The optional
Claw pack mirrors the mod setting (zero by default).
"""

from .definitions import BoardGameClass
from .rare_reward_deck import draw_rare_offer
from .rng import RNG


COMMON_CARDS: dict[BoardGameClass, tuple[str, ...]] = {
    BoardGameClass.IRONCLAD: (
        "BGAnger", "BGBody Slam", "BGCleave", "BGClothesline", "BGFlex",
        "BGHavoc", "BGHeavy Blade", "BGIron Wave", "BGPommel Strike",
        "BGSeeing Red", "BGShrug It Off", "BGTrue Grit", "BGTwin Strike",
        "BGWarcry", "BGWild Strike",
    ),
    BoardGameClass.SILENT: (
        "BGAcrobatics", "BGBackflip", "BGBladeDance", "BGCloakAndDagger",
        "BGDaggerSpray", "BGDaggerThrow", "BGDeadlyPoison", "BGDeflect",
        "BGDodgeAndRoll", "BGPoisonedStab", "BGPrepared", "BGSlice",
        "BGSneakyStrike",
    ),
    BoardGameClass.DEFECT: (
        "BGBallLightning", "BGBarrage", "BGChaos", "BGChargeBattery",
        "BGClaw", "BGColdSnap", "BGCompileDriver", "BGCoolheaded",
        "BGGoForTheEyes", "BGLeap", "BGRecursion", "BGScrape", "BGSkim",
        "BGSteamBarrier", "BGSweepingBeam",
    ),
    BoardGameClass.WATCHER: (
        "BGCollect", "BGConsecrate", "BGCrescendo", "BGCutThroughFate",
        "BGEmptyBody", "BGEmptyFist", "BGFlurryOfBlows", "BGFlyingSleeves",
        "BGHalt", "BGJustLucky", "BGProtect", "BGThirdEye",
        "BGTranquility",
    ),
}

UNCOMMON_CARDS: dict[BoardGameClass, tuple[str, ...]] = {
    BoardGameClass.IRONCLAD: (
        "BGBattle Trance", "BGBlood for Blood", "BGBurning Pact", "BGCarnage",
        "BGClash", "BGCombust", "BGDark Embrace", "BGDisarm", "BGEntrench",
        "BGEvolve", "BGFeel No Pain", "BGFire Breathing", "BGFlame Barrier",
        "BGGhostly Armor", "BGHeadbutt", "BGInflame", "BGMetallicize",
        "BGPerfected Strike", "BGPower Through", "BGRage", "BGRampage",
        "BGRupture", "BGSecond Wind", "BGSentinel", "BGSever Soul",
        "BGShockwave", "BGSpot Weakness", "BGWhirlwind",
    ),
    BoardGameClass.SILENT: (
        "BGAccuracy", "BGAllOutAttack", "BGBackstab", "BGBane", "BGBlur",
        "BGBouncingFlask", "BGCalculatedGamble", "BGCatalyst", "BGChoke",
        "BGConcentrate", "BGCripplingCloud", "BGDash", "BGDistraction",
        "BGEscapePlan", "BGExpertise", "BGFinisher", "BGFlechettes",
        "BGFootwork", "BGInfinite Blades", "BGLegSweep", "BGMasterful Stab",
        "BGNoxiousFumes", "BGOutmaneuver", "BGPiercingWail", "BGPredator",
        "BGReflex", "BGRiddleWithHoles", "BGSetup", "BGSkewer",
        "BGTactician", "BGTerror", "BGWellLaidPlans",
    ),
    BoardGameClass.DEFECT: (
        "BGBeamCell", "BGBlizzard", "BGCapacitor", "BGConsume", "BGDarkness",
        "BGDoomAndGloom", "BGDoubleEnergy", "BGEquilibrium", "BGFTL",
        "BGForceField", "BGFusion", "BGGlacier", "BGHeatsinks", "BGHologram",
        "BGLoop", "BGMachineLearning", "BGMelter", "BGOverclock",
        "BGRecycle", "BGReinforcedBody", "BGReprogram", "BGStack", "BGStorm",
        "BGStreamline", "BGSunder", "BGTURBO", "BGTempest",
    ),
    BoardGameClass.WATCHER: (
        "BGBattleHymn", "BGCarveReality", "BGConclude", "BGCrushJoints",
        "BGEmptyMind", "BGFearNoEvil", "BGForeignInfluence", "BGForesight",
        "BGIndignation", "BGInnerPeace", "BGLikeWater", "BGMeditate",
        "BGMentalFortress", "BGNirvana", "BGPerseverance", "BGPray",
        "BGProstrate", "BGReachHeaven", "BGRushdown", "BGSandsOfTime",
        "BGSashWhip", "BGSignatureMove", "BGSimmeringFury", "BGStudy",
        "BGSwivel", "BGTalkToTheHand", "BGTantrum", "BGWallop",
        "BGWeave", "BGWindmillStrike", "BGWorship", "BGWreathOfFlame",
    ),
}

_TICKETS = {
    BoardGameClass.IRONCLAD: "BGGoldenTicket_R",
    BoardGameClass.SILENT: "BGGoldenTicket_G",
    BoardGameClass.DEFECT: "BGGoldenTicket_B",
    BoardGameClass.WATCHER: "BGGoldenTicket_W",
}


def golden_ticket_key(character: BoardGameClass) -> str:
    return _TICKETS[character]


def shuffled_normal_reward_deck(character: BoardGameClass, seed: int, *,
                                claw_pack_count: int = 0,
                                rng: RNG | None = None) -> tuple[str, ...]:
    if not isinstance(character, BoardGameClass):
        raise ValueError("normal reward deck needs a board-game character")
    if type(claw_pack_count) is not int or claw_pack_count not in (0, 2, 3, 4, 5, 6, 7, 8):
        raise ValueError("Claw pack count must be zero or two through eight")
    commons = COMMON_CARDS[character]
    if character == BoardGameClass.DEFECT and claw_pack_count:
        commons = tuple(key for key in commons if key != "BGClaw")
    cards = [golden_ticket_key(character)] * 2
    cards.extend(key for key in commons for _ in range(2))
    cards.extend(UNCOMMON_CARDS[character])
    if character == BoardGameClass.DEFECT:
        cards.extend(["BGClaw2"] * claw_pack_count)
    (rng if rng is not None else RNG(seed)).shuffle(cards)
    return tuple(cards)


def draw_normal_offer(deck: tuple[str, ...], rare_deck: tuple[str, ...],
                      count: int = 3) -> tuple[tuple[str, ...], tuple[str, ...], tuple[str, ...]]:
    """Rotate physical draws; Golden Tickets replace their preview with a Rare."""
    offer, _, normal_rotated, rare_rotated = draw_normal_offer_with_origins(deck, rare_deck, count)
    return offer, normal_rotated, rare_rotated


def draw_normal_offer_with_origins(deck: tuple[str, ...], rare_deck: tuple[str, ...],
                                   count: int = 3, *, allow_unfilled: bool = False
                                   ) -> tuple[tuple[str, ...], tuple[bool, ...],
                                              tuple[str, ...], tuple[str, ...]]:
    """Return previews and their origins, optionally leaving unstocked slots empty."""
    if type(count) is not int or count <= 0 or (not deck and not allow_unfilled):
        raise ValueError("normal reward draw needs a positive count and nonempty deck")
    offer: list[str] = []
    rare_flags: list[bool] = []
    for _ in range(count if deck else 0):
        key = deck[0]
        deck = deck[1:] + deck[:1]
        from_rare = key in _TICKETS.values()
        if from_rare:
            if allow_unfilled and not rare_deck:
                continue
            rare, rare_deck = draw_rare_offer(rare_deck, 1)
            key = rare[0]
        offer.append(key)
        rare_flags.append(from_rare)
    return tuple(offer), tuple(rare_flags), deck, rare_deck


def take_normal_reward_draw(deck: tuple[str, ...], rare_deck: tuple[str, ...]
                            ) -> tuple[str, tuple[str, ...], tuple[str, ...]]:
    """Take the physical reward copy drawn, rotating a ticket if drawn."""
    (key,), (from_rare,), normal_rotated, rare_rotated = draw_normal_offer_with_origins(
        deck, rare_deck, 1)
    if from_rare:
        return key, normal_rotated, rare_rotated[:-1]
    return key, normal_rotated[:-1], rare_rotated


def remove_normal_reward_copy(deck: tuple[str, ...], key: str) -> tuple[str, ...]:
    try:
        index = deck.index(key)
    except ValueError as error:
        raise ValueError("card is not in the normal reward deck") from error
    return deck[:index] + deck[index + 1:]
