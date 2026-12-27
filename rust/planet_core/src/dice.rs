//! Combat dice / damage formula, ported from `scripts/systems/combat_system.gd`.
//!
//! Mirrored pure functions:
//!   - `CombatSystem.calc_raw(atk_stats, cfg, damage_die, crit)`
//!   - `CombatSystem.calc_damage(atk_stats, def_stats, cfg, damage_die, crit)`
//!   - the hit/crit/miss + d6 part of `CombatSystem._roll_attack(...)`
//!
//! Config values are compiled in from `data/combat.json` at v1.1.0. If that
//! file changes, update `CombatConfig::default()` and the cross-language test
//! (`tests/test_rust_core.gd`) will fail until the Rust constants match.

/// Subset of `data/combat.json` used by the dice formula.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct CombatConfig {
    pub dice_sides: i64,
    pub miss_face: i64,
    pub crit_face: i64,
    pub crit_multiplier: f64,
    pub damage_dice: i64,
    pub hit_dc: f64,
    pub armor_absorb: f64,
    pub min_damage: f64,
}

impl Default for CombatConfig {
    fn default() -> Self {
        Self {
            dice_sides: 20,
            miss_face: 1,
            crit_face: 20,
            crit_multiplier: 2.0,
            damage_dice: 6,
            hit_dc: 10.0,
            armor_absorb: 1.0,
            min_damage: 1.0,
        }
    }
}

/// GDScript clamps resistances to `0.0 .. 0.99` in both `_roll_attack` and
/// `calc_damage`; `max_resistance` from the JSON is not used by this formula.
pub const MAX_RESIST_USED_BY_FORMULA: f64 = 0.99;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RollResult {
    pub roll: i64,
    pub hit: bool,
    pub crit: bool,
    pub damage_die: i64,
    pub raw: f64,
    pub resist: f64,
    pub damage: f64,
    pub accuracy: f64,
    pub dc: f64,
    pub armor: f64,
}

/// Raw hit damage: `(stats.damage + d6) * (crit ? crit_multiplier : 1)`, >= 0.
/// No resistance/armor applied. Matches `CombatSystem.calc_raw`.
pub fn calc_raw(damage: f64, damage_die: i64, crit: bool, cfg: &CombatConfig) -> f64 {
    let mut base = damage + damage_die as f64;
    if crit {
        base *= cfg.crit_multiplier;
    }
    base.max(0.0)
}

/// Final damage: raw -> resistance -> armor -> minimum, snapped to 0.01.
/// Matches `CombatSystem.calc_damage` (including `snappedf(final, 0.01)` and
/// the early return of 0.0 when raw damage is non-positive).
pub fn calc_damage(
    damage: f64,
    damage_die: i64,
    crit: bool,
    armor: f64,
    resist: f64,
    cfg: &CombatConfig,
) -> f64 {
    let raw = calc_raw(damage, damage_die, crit, cfg);
    if raw <= 0.0 {
        return 0.0;
    }
    let r = resist.clamp(0.0, MAX_RESIST_USED_BY_FORMULA);
    let after_resist = raw * (1.0 - r);
    let armor_total = armor.max(0.0) * cfg.armor_absorb;
    let final_damage = (after_resist - armor_total).max(cfg.min_damage);
    // snappedf(final, 0.01) == round(final / 0.01) * 0.01
    (final_damage / 0.01).round() * 0.01
}

/// One attack roll: d20 hit/crit/miss, then d6 damage only on a hit.
/// Consumes RNG exactly like `CombatSystem._roll_attack` with DetRng:
/// one `randi_range(1, dice_sides)` draw, then (on hit) one d6 draw.
pub fn roll_attack(
    rng: &mut crate::rng::DetRng,
    accuracy: f64,
    damage: f64,
    evasion: f64,
    armor: f64,
    resist: f64,
    cfg: &CombatConfig,
) -> RollResult {
    let dice_sides = cfg.dice_sides.max(2);
    let miss_face = cfg.miss_face.clamp(1, dice_sides);
    let crit_face = cfg.crit_face.clamp(1, dice_sides);

    let roll = rng.randi_range(1, dice_sides);
    let dc = cfg.hit_dc + evasion;
    let mut hit = false;
    let mut crit = false;
    if roll == crit_face {
        hit = true;
        crit = true;
    } else if roll != miss_face && (roll as f64) + accuracy >= dc {
        hit = true;
    }

    let clamped_resist = resist.clamp(0.0, MAX_RESIST_USED_BY_FORMULA);
    let mut damage_die = 0_i64;
    let mut raw = 0.0_f64;
    let mut final_damage = 0.0_f64;
    if hit {
        let damage_dice = cfg.damage_dice.max(1);
        damage_die = rng.randi_range(1, damage_dice);
        raw = calc_raw(damage, damage_die, crit, cfg);
        final_damage = calc_damage(damage, damage_die, crit, armor, resist, cfg);
    }

    RollResult {
        roll,
        hit,
        crit,
        damage_die,
        raw,
        resist: clamped_resist,
        damage: final_damage,
        accuracy,
        dc,
        armor,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rng::DetRng;

    #[test]
    fn calc_raw_matches_gdscript_examples() {
        let cfg = CombatConfig::default();
        assert_eq!(calc_raw(2.0, 4, false, &cfg), 6.0);
        assert_eq!(calc_raw(2.0, 4, true, &cfg), 12.0);
        assert_eq!(calc_raw(0.0, 1, false, &cfg), 1.0);
        // Never negative; crit on negative base still yields 0.
        assert_eq!(calc_raw(-10.0, 1, false, &cfg), 0.0);
        assert_eq!(calc_raw(-10.0, 1, true, &cfg), 0.0);
    }

    #[test]
    fn calc_damage_matches_gdscript_examples() {
        let cfg = CombatConfig::default();
        // GDScript probe: CombatSystem.calc_damage({"damage": 2}, {"armor": 1, "resistances": {"blunt": 0.25}}, cfg, 4, true)
        // raw 12 -> resist 9 -> armor 1 -> 8.
        assert_eq!(calc_damage(2.0, 4, true, 1.0, 0.25, &cfg), 8.0);
        assert_eq!(calc_damage(2.0, 4, false, 1.0, 0.0, &cfg), 5.0);
        assert_eq!(calc_damage(2.0, 4, false, 1.0, 0.5, &cfg), 2.0);
        // Minimum damage applies after armor.
        assert_eq!(calc_damage(2.0, 4, false, 10.0, 0.0, &cfg), 1.0);
        // Resistance is clamped to 0.99 (not the JSON's max_resistance 0.85).
        assert_eq!(calc_damage(100.0, 0, false, 0.0, 5.0, &cfg), 1.0);
        // Negative armor is treated as zero.
        assert_eq!(calc_damage(2.0, 4, false, -5.0, 0.0, &cfg), 6.0);
        // Raw <= 0 returns exactly 0, not min_damage.
        assert_eq!(calc_damage(-10.0, 1, false, 0.0, 0.0, &cfg), 0.0);
        // Snapping to 0.01: (3 + 1) * (1 - 0.333) = 2.668 -> 2.568 after armor -> 2.57.
        assert!((calc_damage(3.0, 1, false, 0.1, 0.333, &cfg) - 2.57).abs() < 1e-9);
    }

    #[test]
    fn roll_golden_default_stats() {
        // GDScript probe: accuracy 4, damage 2, evasion 0, armor 0, resist 0.
        let cfg = CombatConfig::default();
        let cases: &[(i64, i64, bool, bool, i64, f64, f64)] = &[
            (0, 14, true, false, 1, 3.0, 3.0),
            (1, 13, true, false, 2, 4.0, 4.0),
            (2, 8, true, false, 1, 3.0, 3.0),
            (3, 7, true, false, 4, 6.0, 6.0),
            (4, 10, true, false, 3, 5.0, 5.0),
            (5, 9, true, false, 4, 6.0, 6.0),
            (7, 3, false, false, 0, 0.0, 0.0),
            (42, 10, true, false, 5, 7.0, 7.0),
            (12345, 4, false, false, 0, 0.0, 0.0),
        ];
        for &(seed, roll, hit, crit, die, raw, dmg) in cases {
            let mut rng = DetRng::new(seed);
            let r = roll_attack(&mut rng, 4.0, 2.0, 0.0, 0.0, 0.0, &cfg);
            assert_eq!(r.roll, roll, "seed {seed} roll");
            assert_eq!(r.hit, hit, "seed {seed} hit");
            assert_eq!(r.crit, crit, "seed {seed} crit");
            assert_eq!(r.damage_die, die, "seed {seed} die");
            assert_eq!(r.raw, raw, "seed {seed} raw");
            assert_eq!(r.damage, dmg, "seed {seed} damage");
        }
    }

    #[test]
    fn natural_20_is_crit_and_natural_1_is_miss() {
        let cfg = CombatConfig::default();
        let mut found_crit = false;
        let mut found_miss = false;
        for seed in 0..2000_i64 {
            let r = roll_attack(&mut DetRng::new(seed), 100.0, 2.0, 0.0, 0.0, 0.0, &cfg);
            if r.roll == 20 {
                found_crit = true;
                assert!(r.hit && r.crit);
                assert_eq!(r.damage_die >= 1 && r.damage_die <= 6, true);
                assert!(r.raw >= 4.0);
            } else if r.roll == 1 {
                found_miss = true;
                assert!(!r.hit && !r.crit);
                assert_eq!(r.damage_die, 0);
                assert_eq!(r.damage, 0.0);
            }
        }
        assert!(found_crit, "expected at least one natural 20 within 2000 seeds");
        assert!(found_miss, "expected at least one natural 1 within 2000 seeds");
    }
}
