from pathlib import Path
from runpy import run_path


report = run_path(str(Path(__file__).resolve().parents[1] / "scripts/catalog_coverage.py"))["report"]


def test_pinned_orbs_are_in_inventory_and_registered():
    coverage = report()
    assert coverage["source_files"]["orbs"] == 4
    assert coverage["with_playable_module"]["orbs"] == 3
    assert "orbs/DefaultOrb.java" in coverage["unmapped_source_paths"]
    assert not coverage["modules_without_source_citation"]
    assert not coverage["unregistered_modules"]
