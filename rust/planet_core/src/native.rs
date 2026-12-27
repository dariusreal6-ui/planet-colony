//! Godot-facing class `PlanetNative` (RefCounted).
//!
//! This module is a thin, stateless translation layer: every method delegates
//! to the pure modules. The GDScript bridge `RustCore` calls these methods via
//! `ClassDB.instantiate("PlanetNative")`. Float arguments/results use f64:
//! Godot's `Variant::FLOAT` and GDScript `float` are 64-bit even in stock
//! single-precision builds (f32 would lose precision at 0.01-damage snapping).

use godot::builtin::{Array, Dictionary, GString, PackedFloat64Array, PackedInt64Array, Vector2i};
use godot::prelude::*;

use crate::dice::{self, CombatConfig};
use crate::hex;
use crate::rng::DetRng;
use crate::{GEXT_VERSION, GODOT_API, VERSION};

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
struct PlanetNative {}

#[godot_api]
impl PlanetNative {
    /// e.g. "planet_core 0.1.0 (gdext 0.2.4, Godot API 4.3)".
    #[func]
    fn version(&self) -> GString {
        GString::from(format!(
            "planet_core {VERSION} (gdext {GEXT_VERSION}, Godot API {GODOT_API})"
        ))
    }

    /// Always "rust" when called on the native class.
    #[func]
    fn backend(&self) -> GString {
        GString::from("rust")
    }

    /// Runs the compiled-in golden-vector self-test of all ported modules.
    #[func]
    fn health(&self) -> bool {
        crate::self_test()
    }

    // ------------------------------------------------------------------ RNG

    /// Initial internal state of `DetRng.new(seed)` (diagnostics/tests).
    #[func]
    fn rng_seed_state(&self, seed: i64) -> i64 {
        i64::from(DetRng::new(seed).state())
    }

    /// First `next_u32()` of a fresh `DetRng.new(seed)`.
    #[func]
    fn rng_next(&self, seed: i64) -> i64 {
        i64::from(DetRng::new(seed).next_u32())
    }

    /// `count` consecutive `next_u32()` values of `DetRng.new(seed)`.
    #[func]
    fn rng_sequence(&self, seed: i64, count: i64) -> PackedInt64Array {
        let count = count.clamp(0, 1_000_000) as usize;
        let mut rng = DetRng::new(seed);
        let mut out = Vec::with_capacity(count);
        for _ in 0..count {
            out.push(i64::from(rng.next_u32()));
        }
        PackedInt64Array::from(out)
    }

    /// First `randf()` of a fresh `DetRng.new(seed)`.
    #[func]
    fn rng_randf(&self, seed: i64) -> f64 {
        DetRng::new(seed).randf()
    }

    /// `DetRng.new(seed).randi_range(from, to)`.
    #[func]
    fn rng_range(&self, seed: i64, from: i64, to: i64) -> i64 {
        DetRng::new(seed).randi_range(from, to)
    }

    /// `DetRng.new(seed).chance(probability)`.
    #[func]
    fn rng_chance(&self, seed: i64, probability: f64) -> bool {
        DetRng::new(seed).chance(probability)
    }

    /// `DetRng.new(seed).pick_weighted(weights)`.
    #[func]
    fn rng_pick_weighted(&self, seed: i64, weights: PackedFloat64Array) -> i64 {
        DetRng::new(seed).pick_weighted(weights.as_slice())
    }

    /// Internal state after `DetRng.new(seed).fork(salt)`.
    #[func]
    fn rng_fork_state(&self, seed: i64, salt: i64) -> i64 {
        i64::from(DetRng::new(seed).fork(salt).state())
    }

    // ------------------------------------------------------------------ Hex

    /// Cube distance between two axial coordinates.
    #[func]
    fn hex_distance(&self, a: Vector2i, b: Vector2i) -> i64 {
        i64::from(hex::distance((a.x, a.y), (b.x, b.y)))
    }

    /// Distance between two odd-r offset coordinates.
    #[func]
    fn hex_offset_distance(&self, col_a: i64, row_a: i64, col_b: i64, row_b: i64) -> i64 {
        i64::from(hex::offset_distance(
            (col_a as i32, row_a as i32),
            (col_b as i32, row_b as i32),
        ))
    }

    /// Six axial neighbours in the fixed `HexGrid.DIRECTIONS` order.
    #[func]
    fn hex_neighbors(&self, hex_coord: Vector2i) -> Array<Vector2i> {
        Array::from_iter(
            hex::neighbors((hex_coord.x, hex_coord.y))
                .into_iter()
                .map(|(q, r)| Vector2i::new(q, r)),
        )
    }

    /// Odd-r offset (col, row) -> axial (q, r).
    #[func]
    fn offset_to_axial(&self, col: i64, row: i64) -> Vector2i {
        let (q, r) = hex::offset_to_axial(col as i32, row as i32);
        Vector2i::new(q, r)
    }

    /// Axial (q, r) -> odd-r offset (col, row).
    #[func]
    fn axial_to_offset(&self, hex_coord: Vector2i) -> Vector2i {
        let (col, row) = hex::axial_to_offset(hex_coord.x, hex_coord.y);
        Vector2i::new(col, row)
    }

    /// Footprint offsets (axial, center first) for size 1..=6 (clamped).
    #[func]
    fn footprint_offsets(&self, size: i64) -> Array<Vector2i> {
        Array::from_iter(
            hex::footprint_offsets(size.clamp(1, 6) as i32)
                .into_iter()
                .map(|(q, r)| Vector2i::new(q, r)),
        )
    }

    /// Footprint cells in odd-r offset coordinates, center first.
    #[func]
    fn footprint_cells(&self, center: Vector2i, size: i64) -> Array<Vector2i> {
        Array::from_iter(
            hex::footprint_cells((center.x, center.y), size.clamp(1, 6) as i32)
                .into_iter()
                .map(|(col, row)| Vector2i::new(col, row)),
        )
    }

    // ------------------------------------------------------------------ Dice

    /// One attack roll with the compiled-in combat config (combat.json v1.1.0).
    /// Returns {roll, hit, crit, damage_die, raw, resist, damage, dc, accuracy, armor}.
    #[func]
    fn dice_roll(
        &self,
        seed: i64,
        accuracy: f64,
        damage: f64,
        evasion: f64,
        armor: f64,
        resist: f64,
    ) -> Dictionary {
        let cfg = CombatConfig::default();
        let mut rng = DetRng::new(seed);
        let r = dice::roll_attack(
            &mut rng,
            accuracy,
            damage,
            evasion,
            armor,
            resist,
            &cfg,
        );
        let mut d = Dictionary::new();
        d.set("roll", r.roll);
        d.set("hit", r.hit);
        d.set("crit", r.crit);
        d.set("damage_die", r.damage_die);
        d.set("raw", r.raw);
        d.set("resist", r.resist);
        d.set("damage", r.damage);
        d.set("dc", r.dc);
        d.set("accuracy", r.accuracy);
        d.set("armor", r.armor);
        d
    }

    /// Pure damage calculation (no dice): `CombatSystem.calc_damage`.
    #[func]
    fn dice_damage(
        &self,
        damage: f64,
        damage_die: i64,
        crit: bool,
        armor: f64,
        resist: f64,
    ) -> f64 {
        dice::calc_damage(
            damage,
            damage_die,
            crit,
            armor,
            resist,
            &CombatConfig::default(),
        )
    }

    /// The Rust-side subset of `data/combat.json` used by `dice_*`.
    /// The GDScript test compares this with the live JSON to detect drift.
    #[func]
    fn combat_config(&self) -> Dictionary {
        let c = CombatConfig::default();
        let mut d = Dictionary::new();
        d.set("dice_sides", c.dice_sides);
        d.set("miss_face", c.miss_face);
        d.set("crit_face", c.crit_face);
        d.set("crit_multiplier", c.crit_multiplier);
        d.set("damage_dice", c.damage_dice);
        d.set("hit_dc", c.hit_dc);
        d.set("armor_absorb", c.armor_absorb);
        d.set("min_damage", c.min_damage);
        d
    }
}
