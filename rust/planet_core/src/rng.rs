//! Deterministic RNG: bit-for-bit port of `scripts/core/det_rng.gd` (DetRng).
//!
//! GDScript `int` is 64-bit; the generator masks everything to 32 bits.
//! All public functions here take the seed/state as `i64` and return unsigned
//! 32-bit values widened to `i64`, so values are always non-negative in Godot.
//!
//! Keep this file in sync with `scripts/core/det_rng.gd`:
//!   state = (seed ^ 0x9E3779B9) & 0xFFFFFFFF; if state == 0 { state = 0x6D2B79F5 }
//!   next_u32: x ^= x << 13; x ^= x >> 17; x ^= x << 5

pub const SEED_XOR: u32 = 0x9E37_79B9;
pub const ZERO_FALLBACK: u32 = 0x6D2B_79F5;
pub const FORK_SALT_MUL: i64 = 2_654_435_761;

/// xorshift32 generator, identical to the GDScript `DetRng` class.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DetRng {
    state: u32,
}

impl DetRng {
    /// Same as `DetRng.new(seed)` in GDScript (seed is masked to 32 bits).
    pub fn new(seed: i64) -> Self {
        let mut s = (seed as u32) ^ SEED_XOR;
        if s == 0 {
            s = ZERO_FALLBACK;
        }
        Self { state: s }
    }

    /// Current internal state (as exposed by GDScript `get_state()`).
    pub fn state(&self) -> u32 {
        self.state
    }

    /// Same as GDScript `set_state()`: mask to 32 bits, never allow zero.
    pub fn set_state(&mut self, state: u32) {
        self.state = if state == 0 { ZERO_FALLBACK } else { state };
    }

    /// Next unsigned 32-bit value. GDScript: `next_u32()`.
    #[inline]
    pub fn next_u32(&mut self) -> u32 {
        let mut x = self.state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.state = x;
        x
    }

    /// Float in [0, 1). GDScript: `randf()` = next_u32() / 4294967296.0.
    pub fn randf(&mut self) -> f64 {
        f64::from(self.next_u32()) / 4_294_967_296.0
    }

    /// Inclusive integer range. Matches `randi_range(from, to)`:
    /// returns `from` without consuming RNG state when `to <= from`.
    pub fn randi_range(&mut self, from: i64, to: i64) -> i64 {
        if to <= from {
            return from;
        }
        let span = (to as i128) - (from as i128) + 1;
        (from as i128 + (i128::from(self.next_u32()) % span)) as i64
    }

    /// Same short-circuit semantics as GDScript `chance(probability)`.
    pub fn chance(&mut self, probability: f64) -> bool {
        if probability <= 0.0 {
            return false;
        }
        if probability >= 1.0 {
            return true;
        }
        self.randf() < probability
    }

    /// Weighted index pick. Matches `pick_weighted(weights)`: negative weights
    /// count as 0; an all-zero/empty input returns 0 without consuming RNG.
    pub fn pick_weighted(&mut self, weights: &[f64]) -> i64 {
        let clamp_w = |w: f64| if w > 0.0 { w } else { 0.0 };
        let total: f64 = weights.iter().map(|&w| clamp_w(w)).sum();
        if total <= 0.0 {
            return 0;
        }
        let roll = self.randf() * total;
        let mut acc = 0.0_f64;
        for (i, &w) in weights.iter().enumerate() {
            acc += clamp_w(w);
            if roll < acc {
                return i as i64;
            }
        }
        weights.len().saturating_sub(1) as i64
    }

    /// Matches `fork(salt)`: consumes one `next_u32`, mixes in
    /// `salt * 2654435761` (low 32 bits) and seeds a child RNG with it.
    pub fn fork(&mut self, salt: i64) -> DetRng {
        let mixed = salt.wrapping_mul(FORK_SALT_MUL) as u32;
        let child_seed = self.next_u32() ^ mixed;
        DetRng::new(i64::from(child_seed))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Golden vectors produced by the GDScript reference (Godot 4.3, DetRng).
    const GOLDEN: &[(i64, u32, [u32; 8])] = &[
        (
            0,
            2_654_435_769,
            [
                1_359_758_873, 3_761_132_862, 2_075_758_394, 25_405_621, 3_862_129_951,
                4_186_559_031, 3_122_997_712, 4_244_368_831,
            ],
        ),
        (
            1,
            2_654_435_768,
            [
                1_359_504_952, 3_827_716_927, 3_866_437_631, 332_804_602, 1_758_100_174,
                3_588_655_591, 2_677_480_138, 3_842_175_245,
            ],
        ),
        (
            42,
            2_654_435_731,
            [
                1_369_506_609, 1_227_121_042, 1_742_610_489, 3_639_831_413, 103_786_203,
                2_892_188_545, 1_735_534_600, 1_813_258_001,
            ],
        ),
        (
            123_456_789,
            2_574_038_188,
            [
                4_041_169_232, 1_700_774_378, 825_959_483, 3_794_907_717, 1_532_393_305,
                572_435_815, 32_825_726, 649_502_195,
            ],
        ),
        (
            20_261_225,
            2_667_729_104,
            [
                1_981_772_252, 2_628_977_678, 2_053_503_223, 1_779_708_682, 1_658_168_112,
                13_288_777, 1_411_049_080, 308_912_210,
            ],
        ),
        (
            4_294_967_295,
            1_640_531_526,
            [
                1_359_980_038, 472_492_225, 251_795_321, 4_031_717_487, 2_619_048_846,
                1_630_307_035, 3_750_024_800, 3_965_086_788,
            ],
        ),
    ];

    #[test]
    fn golden_sequences_match_gdscript() {
        for &(seed, state0, expected) in GOLDEN {
            let mut rng = DetRng::new(seed);
            assert_eq!(rng.state(), state0, "initial state for seed {seed}");
            for (i, &want) in expected.iter().enumerate() {
                assert_eq!(rng.next_u32(), want, "seed {seed}, draw {i}");
            }
        }
    }

    #[test]
    fn zero_initial_state_is_never_allowed() {
        // Find a seed that would produce zero after xor: seed = 0x9E3779B9.
        let mut rng = DetRng::new(0x9E37_79B9);
        assert_eq!(rng.state(), ZERO_FALLBACK);
        assert_ne!(rng.next_u32(), 0);
        rng.set_state(0);
        assert_eq!(rng.state(), ZERO_FALLBACK);

        // GDScript masks 64-bit seeds; negative inputs behave like their low 32 bits.
        assert_eq!(DetRng::new(-5).state(), DetRng::new(0xFFFF_FFFB).state());
    }

    #[test]
    fn range_and_consumption_semantics() {
        // GDScript probe: DetRng.new(7).randi_range(1, 20) == 3.
        assert_eq!(DetRng::new(7).randi_range(1, 20), 3);
        // to <= from returns from without consuming state.
        let mut rng = DetRng::new(7);
        let before = rng.state();
        assert_eq!(rng.randi_range(3, 3), 3);
        assert_eq!(rng.randi_range(9, 2), 9);
        assert_eq!(rng.state(), before);
    }

    #[test]
    fn randf_chance_pick_and_fork_match_gdscript() {
        // GDScript probe: DetRng.new(99).randf() twice.
        let mut rng = DetRng::new(99);
        assert!((rng.randf() - 0.31463878508657).abs() < 1e-12);
        assert!((rng.randf() - 0.43432276486419).abs() < 1e-12);

        // chance: trivial probabilities do not consume RNG.
        let mut c = DetRng::new(5);
        let s0 = c.state();
        assert!(!c.chance(0.0));
        assert!(c.chance(1.0));
        assert_eq!(c.state(), s0);
        assert!(DetRng::new(5).chance(0.5));
        assert!(DetRng::new(6).chance(0.5));

        // pick_weighted: seed 11 -> 2 among [1,2,3,4]; seed 12 -> 2 among [0,0,5].
        assert_eq!(DetRng::new(11).pick_weighted(&[1.0, 2.0, 3.0, 4.0]), 2);
        assert_eq!(DetRng::new(12).pick_weighted(&[0.0, 0.0, 5.0]), 2);
        // Negative weights are clamped to 0, all-zero returns 0 without consuming.
        let mut p = DetRng::new(3);
        let ps = p.state();
        assert_eq!(p.pick_weighted(&[0.0, -2.0]), 0);
        assert_eq!(p.pick_weighted(&[]), 0);
        assert_eq!(p.state(), ps);

        // fork: GDScript probe values.
        let mut f = DetRng::new(123);
        let mut child = f.fork(7);
        assert_eq!(child.state(), 2_640_053_131);
        assert_eq!(child.next_u32(), 3_095_449_277);
        let f2 = DetRng::new(-5).fork(0);
        assert_eq!(f2.state(), 3_475_529_531);
    }
}
