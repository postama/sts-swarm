"""Pinned source accounting keeps gameplay gaps distinct from support files."""

from pathlib import Path
from runpy import run_path


report = run_path(str(Path(__file__).resolve().parents[1] /
                      "scripts/catalog_coverage.py"))["report"]


def test_every_unmapped_source_file_is_pending_or_explicitly_triaged():
    coverage = report()
    unmapped = set(coverage["unmapped_source_paths"])
    pending = set(coverage["pending_source_paths"])
    triaged = coverage["triaged_source_paths"]
    assert unmapped == pending | set(triaged)
    assert not pending & set(triaged)
    assert triaged["cards/BGGoldenTicket_G.java"] == "shared"
    assert triaged["orbs/DefaultOrb.java"] == "support"
    assert triaged["cards/BGStatus/BGDesync.java"] == "disabled"


def test_active_source_gaps_remain_visible_after_triage():
    pending = set(report()["pending_source_paths"])
    assert {"cards/BGGreen/BGCorpseExplosion.java",
            "cards/BGPurple/BGCarveReality.java",
            "relics/BGEnchiridion.java",
            "monsters/bgbeyond/BGDarkling.java",
            "powers/BGCorpseExplosionPower.java"} <= pending
