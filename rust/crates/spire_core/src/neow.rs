//! Neow's starting reward pool, definition lookup, and seeded blessing draw
//! (`Spire.Neow`).

use crate::catalog::{BoardGameCatalog, RunEventDefinition};
use crate::rng::Rng;
use crate::run_event::RunEventState;
use crate::run_items::RunItems;

/// Neow blessing deck helpers (`Spire.Neow`).
pub struct Neow;

impl Neow {
    /// Returns the blessing keys available for `colorless_unlocked` (`Spire.Neow.pool/1`).
    pub fn pool(catalog: &BoardGameCatalog, colorless_unlocked: bool) -> &[String] {
        if colorless_unlocked {
            &catalog.neow.pool_colorless
        } else {
            &catalog.neow.pool_base
        }
    }

    /// Fetches a Neow `RunEventDefinition` by blessing key (`Spire.Neow.definition/1`).
    pub fn fetch<'a>(
        catalog: &'a BoardGameCatalog,
        key: &str,
    ) -> Result<&'a RunEventDefinition, String> {
        catalog
            .neow
            .definitions
            .get(key)
            .ok_or_else(|| format!("unknown Neow definition: {key}"))
    }

    /// Draws a Neow blessing definition using `rng.random()` (`Neow.draw/3` prior to `RunEvent::reveal`).
    pub fn draw_definition<'a>(
        catalog: &'a BoardGameCatalog,
        colorless_unlocked: bool,
        mut rng: Rng,
    ) -> Result<(&'a RunEventDefinition, Rng), String> {
        let cards = Self::pool(catalog, colorless_unlocked);
        if cards.is_empty() {
            return Err("Neow blessing pool is empty".to_owned());
        }
        let value = rng.random();
        let idx = ((value * (cards.len() as f64)) as usize).min(cards.len() - 1);
        let def = Self::fetch(catalog, &cards[idx])?;
        Ok((def, rng))
    }

    /// Draws and reveals a Neow blessing `RunEventState` (`Spire.Neow.draw/3`).
    pub fn draw(
        catalog: &BoardGameCatalog,
        items: &RunItems,
        rng: Rng,
        colorless_unlocked: bool,
    ) -> Result<(RunEventState, Rng), String> {
        let (def, rng) = Self::draw_definition(catalog, colorless_unlocked, rng)?;
        RunEventState::reveal(def.clone(), items, rng, None)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn load_catalog() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    #[test]
    fn pool_filters_colorless_blessings_and_fetch_resolves_all() {
        let catalog = load_catalog();
        let base = Neow::pool(&catalog, false);
        let all = Neow::pool(&catalog, true);

        assert_eq!(base.len(), 14);
        assert_eq!(all.len(), 20);
        for key in base {
            assert!(!key.contains('=') && !key.contains(')'));
        }
        for key in all {
            let def = Neow::fetch(&catalog, key).unwrap();
            assert_eq!(def.key, "neow");
            assert_eq!(def.options.len(), 3);
        }
        assert!(Neow::fetch(&catalog, "nonexistent").is_err());
    }

    #[test]
    fn draw_definition_picks_deterministically_matching_rng_random() {
        let catalog = load_catalog();
        for colorless in [false, true] {
            for seed in [0i64, 1, 42, 999] {
                let mut expected_rng = Rng::new(seed);
                let val = expected_rng.random();
                let pool = Neow::pool(&catalog, colorless);
                let expected_key = &pool[(val * (pool.len() as f64)) as usize];
                let expected_def = Neow::fetch(&catalog, expected_key).unwrap();

                let (def, next_rng) =
                    Neow::draw_definition(&catalog, colorless, Rng::new(seed)).unwrap();
                assert_eq!(def, expected_def);
                assert_eq!(next_rng.state(), expected_rng.state());
            }
        }
    }

    #[test]
    fn draw_reveals_run_event_state_and_resolves_blessing() {
        use crate::catalog::Catalog;
        use crate::run_event::{EventAdvance, RunEventState};
        use crate::run_items::RunItemsOptions;
        use crate::state::State;
        use crate::types::{Actor, ActorRole};
        use std::collections::BTreeMap;

        let catalog = load_catalog();
        let strike = catalog.card("BGStrike_R").unwrap().clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let rt_cat = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 10, 10).unwrap();
        p.gold = 5;
        actors.insert("p".to_owned(), p);
        let state = State::new(actors, 0).unwrap();

        let items = RunItems::new(
            state,
            "p",
            rt_cat,
            vec!["s1".to_owned()],
            RunItemsOptions::default(),
        )
        .unwrap();

        let (event, rng_after): (RunEventState, Rng) =
            Neow::draw(&catalog, &items, Rng::new(42), false).unwrap();
        assert_eq!(event.definition.key, "neow");
        assert_eq!(event.stage.as_deref(), Some("intro"));
        assert!(event.option.is_none());
        let (expected_def, expected_rng) =
            Neow::draw_definition(&catalog, false, Rng::new(42)).unwrap();
        assert_eq!(&event.definition, expected_def);
        assert_eq!(rng_after.state(), expected_rng.state());

        let acts = event.actions(&items, None).unwrap();
        assert!(!acts.is_empty());
        let chosen = event.choose(&acts[0].key, None).unwrap();
        let res = chosen.advance(items, rng_after).unwrap();
        assert!(matches!(
            res,
            EventAdvance::Waiting { .. } | EventAdvance::Done { .. }
        ));
    }
}
