mod common;

use common::fixtures::{
    load_fixture, load_fixture_value, ChoicesFixtureSuite, CombatFixtureSuite, DieFixtureSuite,
    ReactionsFixtureSuite,
};
use common::oracle::ElixirOracle;
use spire_core::catalog::BoardGameCatalog;

#[test]
fn sim_fixtures_and_catalog_parse_cleanly() {
    let catalog_path = ElixirOracle::repo_root()
        .join("rust")
        .join("data")
        .join("board_game_catalog.json");
    let catalog_raw = std::fs::read_to_string(&catalog_path)
        .unwrap_or_else(|e| panic!("failed to read {}: {e}", catalog_path.display()));
    let catalog = BoardGameCatalog::from_json(&catalog_raw).expect("parse board_game_catalog.json");
    assert_eq!(catalog.version, 1);

    let combat: CombatFixtureSuite = load_fixture("combat.json");
    assert_eq!(combat.schema_version, 1);
    assert!(!combat.cases.is_empty());

    let reactions: ReactionsFixtureSuite = load_fixture("reactions.json");
    assert_eq!(reactions.cases.len(), 8);

    let choices: ChoicesFixtureSuite = load_fixture("choices.json");
    assert_eq!(choices.cases.len(), 16);

    let die: DieFixtureSuite = load_fixture("die.json");
    assert!(!die.cases.is_empty());

    for name in [
        "codec_v1.json",
        "card_play.json",
        "shivs.json",
        "poison.json",
        "scry.json",
        "card_supply.json",
        "timed_power.json",
        "card_copies.json",
        "card_attachments.json",
        "defeat_bonuses.json",
        "selected_hits.json",
    ] {
        let doc = load_fixture_value(name);
        assert!(doc.is_object(), "{name} should be a JSON object");
    }
}
