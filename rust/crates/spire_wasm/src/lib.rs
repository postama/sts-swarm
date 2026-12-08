//! Browser WebAssembly entrypoints for `spire_core`.

use spire_core::rng::Rng;
use wasm_bindgen::prelude::*;

/// Smoke entrypoint verifying `spire_core` SplitMix64 RNG in WebAssembly.
#[wasm_bindgen]
pub fn rng_next53(seed: i64) -> u64 {
    let mut rng = Rng::new(seed);
    rng.next53()
}
