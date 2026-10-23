"""Named enemy groups registered by the pinned board-game mod."""

from .shield_and_spear import ENCOUNTER as SHIELD_AND_SPEAR
from .donu_and_deca import ENCOUNTER as DONU_AND_DECA
from .three_cultists import ENCOUNTER as THREE_CULTISTS
from .easy_small_slimes import ENCOUNTER as EASY_SMALL_SLIMES
from .two_louse import ENCOUNTER as TWO_LOUSE
from .cultist_and_louse import ENCOUNTER as CULTIST_AND_LOUSE
from .cultist_and_spike_slime import ENCOUNTER as CULTIST_AND_SPIKE_SLIME
from .slime_trio import ENCOUNTER as SLIME_TRIO
from .three_louse_hard import ENCOUNTER as THREE_LOUSE_HARD
from .fungi_beasts import ENCOUNTER as FUNGI_BEASTS
from .three_sentries import ENCOUNTER as THREE_SENTRIES, make_three_sentries
from .a7_spheric_guardian_and_sentry import ENCOUNTER as A7_SPHERIC_GUARDIAN_AND_SENTRY
from .a7_looter_and_acid_slime import ENCOUNTER as A7_LOOTER_AND_ACID_SLIME
from .a7_jaw_worm_and_spike_slime import ENCOUNTER as A7_JAW_WORM_AND_SPIKE_SLIME
from .jaw_worms_hard import ENCOUNTER as JAW_WORMS_HARD
from .centurion_a import ENCOUNTER as CENTURION_A
from .centurion_b import ENCOUNTER as CENTURION_B
from .looter_hard import ENCOUNTER as LOOTER_HARD
from .another_looter_hard import ENCOUNTER as ANOTHER_LOOTER_HARD
from .chosen_and_cultist import ENCOUNTER as CHOSEN_AND_CULTIST
from .chosen_and_byrd import ENCOUNTER as CHOSEN_AND_BYRD
from .three_byrds import ENCOUNTER as THREE_BYRDS
from .shelled_parasite import ENCOUNTER as SHELLED_PARASITE
from .a7_shelled_parasite_and_fungi_beast import ENCOUNTER as A7_SHELLED_PARASITE_AND_FUNGI_BEAST
from .exploder_and_friends import ENCOUNTER as EXPLODER_AND_FRIENDS
from .repulsor_and_friends import ENCOUNTER as REPULSOR_AND_FRIENDS
from .a7_exploder_and_friends import ENCOUNTER as A7_EXPLODER_AND_FRIENDS
from .a7_repulsor_and_friends import ENCOUNTER as A7_REPULSOR_AND_FRIENDS
from .orb_walker_v23 import ENCOUNTER as ORB_WALKER_V23
from .orb_walker_v32 import ENCOUNTER as ORB_WALKER_V32
from .transient import ENCOUNTER as TRANSIENT
from .maw import ENCOUNTER as MAW
from .writhing_mass import ENCOUNTER as WRITHING_MASS
from .three_darklings import ENCOUNTER as THREE_DARKLINGS
from .giant_head import ENCOUNTER as GIANT_HEAD
from .nemesis import ENCOUNTER as NEMESIS
from .reptomancer import ENCOUNTER as REPTOMANCER
from .time_eater import ENCOUNTER as TIME_EATER
from .awakened_one import ENCOUNTER as AWAKENED_ONE
from .the_heart import ENCOUNTER as THE_HEART
from .jaw_worm_easy import ENCOUNTER as JAW_WORM_EASY
from .jaw_worm_medium import ENCOUNTER as JAW_WORM_MEDIUM
from .cultist import ENCOUNTER as CULTIST
from .large_slime import ENCOUNTER as LARGE_SLIME
from .sneaky_gremlin_team import ENCOUNTER as SNEAKY_GREMLIN_TEAM
from .angry_gremlin_team import ENCOUNTER as ANGRY_GREMLIN_TEAM
from .blue_slaver import ENCOUNTER as BLUE_SLAVER
from .red_slaver import ENCOUNTER as RED_SLAVER
from .looter import ENCOUNTER as LOOTER
from .lagavulin import ENCOUNTER as LAGAVULIN
from .gremlin_nob import ENCOUNTER as GREMLIN_NOB
from .spheric_guardian import ENCOUNTER as SPHERIC_GUARDIAN
from .snake_plant import ENCOUNTER as SNAKE_PLANT, make_snake_plant_encounter
from .snecko import ENCOUNTER as SNECKO
from .book_of_stabbing import ENCOUNTER as BOOK_OF_STABBING
from .gremlin_leader import ENCOUNTER as GREMLIN_LEADER
from .taskmaster import ENCOUNTER as TASKMASTER
from .automaton import ENCOUNTER as AUTOMATON
from .collector import ENCOUNTER as COLLECTOR
from .champ import ENCOUNTER as CHAMP
from .spire_growth import ENCOUNTER as SPIRE_GROWTH
from .hexaghost import ENCOUNTER as HEXAGHOST
from .slime_boss import ENCOUNTER as SLIME_BOSS
from .the_guardian import ENCOUNTER as THE_GUARDIAN


ENCOUNTERS = {encounter.key: encounter for encounter in
              (SHIELD_AND_SPEAR, DONU_AND_DECA, THREE_CULTISTS,
               EASY_SMALL_SLIMES, TWO_LOUSE, CULTIST_AND_LOUSE,
               CULTIST_AND_SPIKE_SLIME, SLIME_TRIO, THREE_LOUSE_HARD,
               FUNGI_BEASTS, THREE_SENTRIES,
               A7_SPHERIC_GUARDIAN_AND_SENTRY,
               A7_LOOTER_AND_ACID_SLIME, A7_JAW_WORM_AND_SPIKE_SLIME,
               JAW_WORMS_HARD, CENTURION_A, CENTURION_B, LOOTER_HARD,
               ANOTHER_LOOTER_HARD, CHOSEN_AND_CULTIST, CHOSEN_AND_BYRD,
               THREE_BYRDS, SHELLED_PARASITE,
               A7_SHELLED_PARASITE_AND_FUNGI_BEAST,
               EXPLODER_AND_FRIENDS, REPULSOR_AND_FRIENDS,
               A7_EXPLODER_AND_FRIENDS, A7_REPULSOR_AND_FRIENDS,
               ORB_WALKER_V23, ORB_WALKER_V32, TRANSIENT, MAW,
               WRITHING_MASS, THREE_DARKLINGS, GIANT_HEAD, NEMESIS,
               REPTOMANCER, TIME_EATER, AWAKENED_ONE, THE_HEART,
               JAW_WORM_EASY, JAW_WORM_MEDIUM, CULTIST, LARGE_SLIME,
               SNEAKY_GREMLIN_TEAM, ANGRY_GREMLIN_TEAM, BLUE_SLAVER,
               RED_SLAVER, LOOTER, LAGAVULIN, GREMLIN_NOB,
               SPHERIC_GUARDIAN, SNAKE_PLANT, SNECKO,
               BOOK_OF_STABBING, GREMLIN_LEADER, TASKMASTER, AUTOMATON,
               COLLECTOR, CHAMP, SPIRE_GROWTH, HEXAGHOST, SLIME_BOSS,
               THE_GUARDIAN)}


ASCENSION_FACTORIES = {
    SNAKE_PLANT.key: make_snake_plant_encounter,
    THREE_SENTRIES.key: make_three_sentries,
}
