"""One-time Block after surviving attack damage; source: powers/BGCurlUpPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target

POWER = PowerDefinition("BGCurl Up", (
    Effect(EffectType.GAIN_CURL_UP, 2, Target.ENEMY),
))
