//! Planet Colony native core: deterministic game logic written in Rust and
//! loaded by Godot 4.3 as a GDExtension.
//!
//! Layout:
//!   - [`rng`]  — DetRng (xorshift32) bit-for-bit port of `scripts/core/det_rng.gd`
//!   - [`hex`]  — axial/offset hex math + building footprints 1..6
//!   - [`dice`] — d20 hit/crit/miss + d6 damage formula from CombatSystem
//!   - [`native`] — Godot class `PlanetNative` exposing the pure core
//!
//! All public logic lives in the pure modules so it can be unit-tested with
//! `cargo test` without starting Godot. The GDScript bridge is
//! `scripts/core/rust_core.gd` (class_name RustCore).

pub mod dice;
pub mod hex;
pub mod native;
pub mod rng;

use godot::prelude::*;

/// GDExtension entry point. `entry_symbol = "gdext_rust_init"` in
/// `addons/planet_core/planet_core.gdextension` (the gdext 0.2 default).
struct PlanetCoreExtension;

#[gdextension]
unsafe impl ExtensionLibrary for PlanetCoreExtension {}

/// Crate version (kept in sync with Cargo.toml and docs).
pub const VERSION: &str = env!("CARGO_PKG_VERSION");
/// Bindings version used for the GDExtension build.
pub const GEXT_VERSION: &str = "0.2.4";
/// Godot API version the extension was generated against.
pub const GODOT_API: &str = "4.3";

/// Cheap compiled-in smoke check used by `PlanetNative.health()`.
///
/// It checks one known golden vector from each ported module. The exhaustive
/// equivalence checks against GDScript live in `tests/test_rust_core.gd` and
/// the module unit tests (`cargo test`).
pub fn self_test() -> bool {
    // RNG: GDScript probe for seed 42.
    let mut rng = rng::DetRng::new(42);
    if rng.next_u32() != 1_369_506_609 || rng.next_u32() != 1_227_121_042 {
        return false;
    }

    // Hex: distance and footprint golden values from GDScript.
    if hex::distance((0, 0), (1, 1)) != 2 {
        return false;
    }
    if hex::footprint_cells((3, 4), 3) != vec![(3, 4), (4, 4), (3, 5)] {
        return false;
    }
    if hex::footprint_offsets(6).len() != 6 || hex::neighbors((0, 0)).len() != 6 {
        return false;
    }

    // Dice: GDScript probe (seed 42, default stats) and calc_damage example.
    let cfg = dice::CombatConfig::default();
    let roll = dice::roll_attack(&mut rng::DetRng::new(42), 4.0, 2.0, 0.0, 0.0, 0.0, &cfg);
    if roll.roll != 10 || !roll.hit || roll.crit || roll.damage_die != 5 || roll.damage != 7.0 {
        return false;
    }
    if (dice::calc_damage(2.0, 4, true, 1.0, 0.25, &cfg) - 8.0).abs() > 1e-9 {
        return false;
    }

    true
}

#[cfg(test)]
mod tests {
    #[test]
    fn compiled_in_health_self_test_passes() {
        assert!(super::self_test());
    }
}
