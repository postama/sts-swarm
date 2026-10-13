"""Spiker's transient proc is represented by its delayed Thorns definition."""

from runpy import run_path
from pathlib import Path


def test_spiker_proc_source_is_accounted_for_by_playable_power():
    report = run_path(str(Path(__file__).resolve().parents[1] /
                          "scripts/catalog_coverage.py"))["report"]()
    assert "powers/BGSpikerPower.java" not in report["unmapped_source_paths"]
    assert "powers/BGSpikerProccedPower.java" not in report["unmapped_source_paths"]
