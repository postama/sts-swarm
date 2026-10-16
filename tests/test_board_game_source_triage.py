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
    assert triaged["powers/BGSplitPower.java"] == "support"
    assert triaged["cards/BGStatus/BGDesync.java"] == "disabled"


def test_pinned_source_inventory_is_accounted_for_without_claiming_gameplay_completion():
    coverage = report()
    assert not coverage["pending_source_paths"]
    assert coverage["triaged_source_paths"]["cards/BGColorless/BGDistilledChaosChoice.java"] == "shared"
    assert coverage["triaged_source_paths"]["cards/BGColorless/BGShivsUseExtraShiv.java"] == "shared"
    assert coverage["triaged_source_paths"]["cards/BGColorless/BGTheCourierConfirmPurchase.java"] == "shared"
