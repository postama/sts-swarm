//! Immutable SplitMix64 stream, bit-for-bit compatible with `Spire.RNG`.

use serde::{Deserialize, Serialize};

/// Deterministic 64-bit SplitMix64 RNG state.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Rng {
    state: u64,
}

impl Rng {
    /// Creates a new RNG from a signed seed, masking to 64 bits identically to `Spire.RNG.new/1`.
    #[inline]
    pub const fn new(seed: i64) -> Self {
        Self { state: seed as u64 }
    }

    /// Creates a new RNG directly from its 64-bit unsigned state.
    #[inline]
    pub const fn from_state(state: u64) -> Self {
        Self { state }
    }

    /// Returns the raw 64-bit internal state.
    #[inline]
    pub const fn state(self) -> u64 {
        self.state
    }

    /// Advances the stream and returns the next 53-bit unsigned integer.
    #[inline]
    pub fn next53(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        (z ^ (z >> 31)) >> 11
    }

    /// Advances the stream and returns a float in `[0.0, 1.0)` with 53 bits of precision.
    #[inline]
    pub fn random(&mut self) -> f64 {
        const SCALE: f64 = (1u64 << 53) as f64;
        (self.next53() as f64) / SCALE
    }

    /// Fisher-Yates shuffle matching `Spire.RNG.shuffle/2` element-for-element.
    pub fn shuffle<T>(&mut self, items: &mut [T]) {
        if items.len() < 2 {
            return;
        }
        for i in (1..items.len()).rev() {
            let value = self.random();
            let j = (value * ((i + 1) as f64)) as usize;
            items.swap(i, j);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Rng;

    // Reference vectors generated directly from Elixir `Spire.RNG`.
    #[test]
    fn matches_elixir_spire_rng_vectors() {
        let cases: &[(i64, u64, [u64; 2], f64, [usize; 10], u64)] = &[
            (
                0,
                0,
                [7956156453446585, 3886858653415212],
                2.6433771592597743e-2,
                [8, 7, 5, 3, 6, 4, 1, 2, 0, 9],
                7681369315911520508,
            ),
            (
                42,
                42,
                [6679422623415661, 1440344771546334],
                0.27860113025513866,
                [5, 9, 8, 2, 7, 4, 1, 6, 0, 3],
                7681369315911520550,
            ),
            (
                100,
                100,
                [1236621791733662, 131422154708755],
                0.24347016773738117,
                [5, 1, 3, 9, 7, 8, 4, 0, 6, 2],
                7681369315911520608,
            ),
            (
                -1,
                18446744073709551615,
                [8051922005355685, 8219944852094672],
                0.21948196289526756,
                [2, 5, 9, 0, 3, 1, 7, 8, 6, 4],
                7681369315911520507,
            ),
        ];

        for &(seed, state0, expected_next, expected_f3, expected_shuf, expected_state4) in cases {
            let mut rng = Rng::new(seed);
            assert_eq!(rng.state(), state0);
            assert_eq!(rng.next53(), expected_next[0]);
            assert_eq!(rng.next53(), expected_next[1]);
            assert_eq!(rng.random().to_bits(), expected_f3.to_bits());
            let mut items: [usize; 10] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
            rng.shuffle(&mut items);
            assert_eq!(items, expected_shuf);
            assert_eq!(rng.state(), expected_state4);
        }
    }

    #[test]
    fn shuffle_handles_empty_and_singleton() {
        let mut rng = Rng::new(7);
        let mut empty: [u32; 0] = [];
        rng.shuffle(&mut empty);
        assert_eq!(rng.state(), 7);

        let mut one = [42u32];
        rng.shuffle(&mut one);
        assert_eq!(one, [42]);
        assert_eq!(rng.state(), 7);
    }
}
