"""Physical encounter lists from the pinned board-game dungeons.

Sources: BGExordium.java, BGTheCity.java, BGTheBeyond.java, BGTheEnding.java,
and AbstractBGDungeon.populateMonsterList(). Each list is shuffled once and
consumed from the top. The Python RNG is deterministic but does not reproduce
Java's exact random stream.
"""

from .definitions import RunRegion
from .rng import RNG


_EXORDIUM_WEAK = (
    "BoardGame:Easy Small Slimes", "BoardGame:Jaw Worm (Easy)",
    "BGCultist", "BoardGame:2 Louse",
)
_EXORDIUM_STRONG = (
    "BoardGame:Cultist and SpikeSlime", "BoardGame:Cultist and Louse",
    "BoardGame:Fungi Beasts", "BoardGame:Slime Trio",
    "BoardGame:3 Louse (Hard)", "BoardGame:Large Slime",
    "BoardGame:Sneaky Gremlin Team", "BoardGame:Angry Gremlin Team",
    "BoardGame:Blue Slaver", "BoardGame:Red Slaver",
)
_EXORDIUM_LOW = ("BoardGame:Jaw Worm (Medium)", "BoardGame:Looter")
_EXORDIUM_HIGH = ("BoardGame:A7 Jaw Worm and Spike Slime",
                  "BoardGame:A7 Looter and Acid Slime")
_EXORDIUM_ELITE = ("BoardGame:Gremlin Nob", "BoardGame:Lagavulin",
                    "BoardGame:3 Sentries")

_CITY_STRONG = (
    "BoardGame:Snecko", "BoardGame:SnakePlant", "BoardGame:3 Byrds",
    "BoardGame:3 Cultists", "BoardGame:Chosen and Cultist",
    "BoardGame:Chosen and Byrd", "BoardGame:Looter (Hard)",
    "BoardGame:Another Looter (Hard)", "BoardGame:Centurion A",
    "BoardGame:Centurion B",
)
_CITY_LOW = ("BoardGame:Shelled Parasite", "BoardGame:SphericGuardian")
_CITY_HIGH = ("BoardGame:A7 Shelled Parasite and Fungi Beast",
              "BoardGame:A7 Spheric Guardian and Sentry A")
_CITY_ELITE = ("BoardGame:Book of Stabbing", "BoardGame:Gremlin Leader",
               "BoardGame:Taskmaster")

_BEYOND_STRONG = (
    "BoardGame:Jaw Worms (Hard)", "BoardGame:Spire Growth",
    "BoardGame:Orb Walker v2.3", "BoardGame:Orb Walker v3.2",
    "BoardGame:Transient", "BoardGame:Maw", "BoardGame:Writhing Mass",
    "BoardGame:3 Darklings",
)
_BEYOND_LOW = ("BoardGame:Exploder and Friends",
               "BoardGame:Repulsor and Friends")
_BEYOND_HIGH = ("BoardGame:A7 Exploder and Friends",
                "BoardGame:A7 Repulsor and Friends")
_BEYOND_ELITE = ("BoardGame:Giant Head", "BoardGame:Nemesis",
                 "BoardGame:Reptomancer")


_BOSS_GROUPS: dict[RunRegion, tuple[str, ...]] = {
    # AbstractBGDungeon.getEncounterPatch maps these source boss-list aliases
    # to the board-game monster groups registered under these playable keys.
    RunRegion.EXORDIUM: ("BoardGame:TheGuardian", "BoardGame:Hexaghost",
                         "BoardGame:SlimeBoss"),
    RunRegion.CITY: ("BoardGame:Automaton", "BoardGame:Collector",
                     "BoardGame:Champ"),
    RunRegion.BEYOND: ("BoardGame:Awakened One", "BoardGame:Time Eater",
                       "BoardGame:Donu and Deca"),
    RunRegion.ENDING: ("BoardGame:The Heart",) * 3,
}


def shuffled_boss_encounter_deck(region: RunRegion, monster_rng: RNG) -> tuple[str, ...]:
    """Shuffle this Act's source boss keys from one monster-stream seed draw."""
    if not isinstance(region, RunRegion):
        raise ValueError("boss deck needs a run region")
    bosses = list(_BOSS_GROUPS[region])
    if region != RunRegion.ENDING:
        shuffle_rng = RNG(int(monster_rng.random() * (1 << 53)))
        shuffle_rng.shuffle(bosses)
    return tuple(bosses)


def shuffled_encounter_decks(region: RunRegion, ascension: int,
                             rng: RNG) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """Generate this Act's normal and elite lists, advancing ``rng``."""
    if not isinstance(region, RunRegion) or type(ascension) is not int or not 0 <= ascension <= 20:
        raise ValueError("invalid region or ascension for encounter decks")
    if region == RunRegion.ENDING:
        ending = ("BoardGame:Shield and Spear",) * 3
        return ending, ending
    if region == RunRegion.EXORDIUM:
        weak = list(_EXORDIUM_WEAK)
        rng.shuffle(weak)
        strong = list(_EXORDIUM_STRONG +
                      (_EXORDIUM_HIGH if ascension >= 7 else _EXORDIUM_LOW))
        elite = list(_EXORDIUM_ELITE)
        rng.shuffle(strong)
        rng.shuffle(elite)
        return (weak[0], *strong), tuple(elite)
    if region == RunRegion.CITY:
        strong = list(_CITY_STRONG + (_CITY_HIGH if ascension >= 7 else _CITY_LOW))
        elite = list(_CITY_ELITE)
    else:
        strong = list(_BEYOND_STRONG + (_BEYOND_HIGH if ascension >= 7 else _BEYOND_LOW))
        elite = list(_BEYOND_ELITE)
    rng.shuffle(strong)
    rng.shuffle(elite)
    return tuple(strong), tuple(elite)
