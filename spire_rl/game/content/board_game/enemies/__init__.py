"""Playable enemy definitions, added only after source and simulation checks."""

from ....definitions import EnemyDefinition
from .torch_head import ENEMY as TORCH_HEAD
from .spike_slime_small import ENEMY as SPIKE_SLIME_SMALL
from .sneaky_gremlin import ENEMY as SNEAKY_GREMLIN
from .sneaky_gremlin_leader import ENEMY as SNEAKY_GREMLIN_LEADER
from .jaw_worm import ENEMY as JAW_WORM, VARIANTS as JAW_WORM_VARIANTS
from .lagavulin import ENEMY as LAGAVULIN, VARIANTS as LAGAVULIN_VARIANTS
from .looter import ENEMY as LOOTER, VARIANTS as LOOTER_VARIANTS
from .fat_gremlin import ENEMY as FAT_GREMLIN
from .darkling import ENEMY as DARKLING, VARIANTS as DARKLING_VARIANTS
from .healer import ENEMY as HEALER, VARIANTS as HEALER_VARIANTS
from .centurion import ENEMY as CENTURION, VARIANTS as CENTURION_VARIANTS
from .donu import ENEMY as DONU, VARIANTS as DONU_VARIANTS
from .deca import ENEMY as DECA, VARIANTS as DECA_VARIANTS
from .acid_slime_large import ENEMY as ACID_SLIME_LARGE, VARIANTS as ACID_SLIME_LARGE_VARIANTS
from .slime_boss import ENEMY as SLIME_BOSS, VARIANTS as SLIME_BOSS_VARIANTS
from .bronze_orb import ENEMY as BRONZE_ORB, VARIANTS as BRONZE_ORB_VARIANTS
from .bronze_automaton import ENEMY as BRONZE_AUTOMATON, VARIANTS as BRONZE_AUTOMATON_VARIANTS
from .angry_gremlin import ENEMY as ANGRY_GREMLIN, VARIANTS as ANGRY_GREMLIN_VARIANTS
from .gremlin_leader import ENEMY as GREMLIN_LEADER, VARIANTS as GREMLIN_LEADER_VARIANTS
from .shelled_parasite import ENEMY as SHELLED_PARASITE, VARIANTS as SHELLED_PARASITE_VARIANTS
from .fungi_beast import ENEMY as FUNGI_BEAST, VARIANTS as FUNGI_BEAST_VARIANTS
from .giant_head import ENEMY as GIANT_HEAD, VARIANTS as GIANT_HEAD_VARIANTS
from .spiker import ENEMY as SPIKER, VARIANTS as SPIKER_VARIANTS
from .byrd import ENEMY as BYRD, VARIANTS as BYRD_VARIANTS
from .transient import ENEMY as TRANSIENT
from .red_louse import ENEMY as RED_LOUSE, VARIANTS as RED_LOUSE_VARIANTS
from .red_slaver import ENEMY as RED_SLAVER
from .repulsor import ENEMY as REPULSOR, VARIANTS as REPULSOR_VARIANTS
from .green_louse import ENEMY as GREEN_LOUSE, VARIANTS as GREEN_LOUSE_VARIANTS
from .gremlin_wizard import ENEMY as GREMLIN_WIZARD
from .cultist import ENEMY as CULTIST
from .corrupt_heart import ENEMY as CORRUPT_HEART, VARIANTS as CORRUPT_HEART_VARIANTS
from .spike_slime_medium import ENEMY as SPIKE_SLIME_MEDIUM, VARIANTS as SPIKE_SLIME_MEDIUM_VARIANTS
from .acid_slime_medium import ENEMY as ACID_SLIME_MEDIUM, VARIANTS as ACID_SLIME_MEDIUM_VARIANTS
from .blue_slaver import ENEMY as BLUE_SLAVER, VARIANTS as BLUE_SLAVER_VARIANTS
from .chosen import ENEMY as CHOSEN, VARIANTS as CHOSEN_VARIANTS
from .exploder import ENEMY as EXPLODER
from .taskmaster import ENEMY as TASKMASTER, VARIANTS as TASKMASTER_VARIANTS
from .spheric_guardian import ENEMY as SPHERIC_GUARDIAN
from .orb_walker import ENEMY as ORB_WALKER, VARIANTS as ORB_WALKER_VARIANTS
from .spire_growth import ENEMY as SPIRE_GROWTH
from .gremlin_nob import ENEMY as GREMLIN_NOB, VARIANTS as GREMLIN_NOB_VARIANTS
from .snake_plant import ENEMY as SNAKE_PLANT, VARIANTS as SNAKE_PLANT_VARIANTS
from .snake_dagger import ENEMY as SNAKE_DAGGER
from .reptomancer import ENEMY as REPTOMANCER, VARIANTS as REPTOMANCER_VARIANTS
from .the_collector import ENEMY as THE_COLLECTOR, VARIANTS as THE_COLLECTOR_VARIANTS
from .champ import ENEMY as CHAMP, VARIANTS as CHAMP_VARIANTS
from .the_guardian import ENEMY as THE_GUARDIAN, VARIANTS as THE_GUARDIAN_VARIANTS
from .awakened_one import ENEMY as AWAKENED_ONE, VARIANTS as AWAKENED_ONE_VARIANTS
from .awakened_one_phase_two import (ENEMY as AWAKENED_ONE_PHASE_TWO,
                                     VARIANTS as AWAKENED_ONE_PHASE_TWO_VARIANTS)
from .maw import ENEMY as MAW, VARIANTS as MAW_VARIANTS
from .mugger import ENEMY as MUGGER
from .sentry import ENEMY as SENTRY, VARIANTS as SENTRY_VARIANTS
from .book_of_stabbing import ENEMY as BOOK_OF_STABBING, VARIANTS as BOOK_OF_STABBING_VARIANTS
from .hexaghost import ENEMY as HEXAGHOST, VARIANTS as HEXAGHOST_VARIANTS
from .snecko import ENEMY as SNECKO
from .test_louse import ENEMY as TEST_LOUSE, VARIANTS as TEST_LOUSE_VARIANTS
from .time_eater import ENEMY as TIME_EATER, VARIANTS as TIME_EATER_VARIANTS
from .nemesis import ENEMY as NEMESIS, VARIANTS as NEMESIS_VARIANTS
from .writhing_mass import ENEMY as WRITHING_MASS
from .spire_spear import ENEMY as SPIRE_SPEAR
from .spire_shield import ENEMY as SPIRE_SHIELD

ENEMIES: dict[str, EnemyDefinition] = {
    enemy.key: enemy for enemy in (*ACID_SLIME_LARGE_VARIANTS, *ACID_SLIME_MEDIUM_VARIANTS,
                                   *AWAKENED_ONE_VARIANTS,
                                   *AWAKENED_ONE_PHASE_TWO_VARIANTS,
                                   *ANGRY_GREMLIN_VARIANTS,
                                   *BLUE_SLAVER_VARIANTS, *BRONZE_AUTOMATON_VARIANTS,
                                   *BRONZE_ORB_VARIANTS,
                                   *BYRD_VARIANTS, *NEMESIS_VARIANTS,
                                   *BOOK_OF_STABBING_VARIANTS,
                                   *CHOSEN_VARIANTS, CULTIST, *CENTURION_VARIANTS, *CHAMP_VARIANTS, *CORRUPT_HEART_VARIANTS, *DARKLING_VARIANTS,
                                   *DECA_VARIANTS,
                                   *DONU_VARIANTS, *THE_COLLECTOR_VARIANTS,
                                   *THE_GUARDIAN_VARIANTS, EXPLODER,
                                   FAT_GREMLIN, *FUNGI_BEAST_VARIANTS, *GIANT_HEAD_VARIANTS, *GREMLIN_NOB_VARIANTS,
                                   *HEXAGHOST_VARIANTS, *HEALER_VARIANTS,
                                   GREMLIN_WIZARD, *GREMLIN_LEADER_VARIANTS, *JAW_WORM_VARIANTS,
                                   *LAGAVULIN_VARIANTS, *LOOTER_VARIANTS, *MAW_VARIANTS,
                                   MUGGER, *ORB_WALKER_VARIANTS, *SENTRY_VARIANTS,
                                   WRITHING_MASS,
                                   SNEAKY_GREMLIN, SNEAKY_GREMLIN_LEADER,
                                   *SHELLED_PARASITE_VARIANTS,
                                   *SLIME_BOSS_VARIANTS,
                                   SNAKE_DAGGER, *REPTOMANCER_VARIANTS, *SNAKE_PLANT_VARIANTS, SNECKO, SPHERIC_GUARDIAN, SPIRE_GROWTH, SPIRE_SPEAR, SPIRE_SHIELD, TRANSIENT, *SPIKER_VARIANTS, SPIKE_SLIME_SMALL,
                                   *SPIKE_SLIME_MEDIUM_VARIANTS, TORCH_HEAD,
                                   *GREEN_LOUSE_VARIANTS, *RED_LOUSE_VARIANTS,
                                   *TEST_LOUSE_VARIANTS, *TIME_EATER_VARIANTS,
                                   RED_SLAVER, *REPULSOR_VARIANTS, *TASKMASTER_VARIANTS)
}
