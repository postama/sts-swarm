"""Elixir (Purity Potion); source: potions/BGElixir.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition("BGElixirPotion", (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 3, Target.SELF),
))
