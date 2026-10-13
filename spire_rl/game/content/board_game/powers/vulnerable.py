"""Owner-relative Vulnerable tokens; source: powers/BGVulnerablePower.java."""

from ....definitions import EffectType, PowerDefinition


POWER = PowerDefinition("BGVulnerable", (), max_stacks=3,
                        status_effect=EffectType.APPLY_VULNERABLE)
