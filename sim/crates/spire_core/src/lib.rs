//! Deterministic core simulator, structured mechanics, features, and MCTS for
//! Slay the Spire: The Board Game.

#[cfg(test)]
mod tests;

pub mod analytics;
pub mod ast;
pub mod baseline;
pub mod belief;
pub mod campaign_self_play;
pub mod card_play;
pub mod catalog;
pub mod choices;
pub mod codec;
pub mod combat;
pub mod consequence;
pub mod enemies;
pub mod eval;
pub mod events;
pub mod experience;
pub mod features;
pub mod mechanics;
pub mod merchant;
pub mod model_observation;
pub mod neow;
pub mod nn;
pub mod policy;
pub mod position;
pub mod powers;
pub mod program;
pub mod resolver;
pub mod rng;
pub mod rollout;
pub mod run;
pub mod run_decks;
pub mod run_encounter_deck;
pub mod run_event;
pub mod run_features;
pub mod run_items;
pub mod run_map;
pub mod run_rewards;
pub mod runner;
pub mod search;
pub mod state;
pub mod subsystems;
pub mod tensor;
pub mod trace;
pub mod types;
