//! Axial/offset hex utilities and building footprints.
//!
//! Ported from `scripts/core/hex_grid.gd` (HexGrid) and
//! `scripts/core/building_footprint.gd` (BuildingFootprint). The geometry is
//! pointy-top, odd-r offset (rows with odd index are shifted right by half a
//! hex). The direction order and footprint shapes are part of the save/rules
//! contract and must stay byte-for-byte identical to GDScript.

/// Neighbour directions in axial (q, r) coordinates, fixed order.
pub const DIRECTIONS: [(i32, i32); 6] = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)];

pub const MAX_FOOTPRINT: i32 = 6;

/// Footprint shapes 1..=6. Index 0 is size 1. Center (0, 0) is always first.
pub const SHAPES: [&[(i32, i32)]; 6] = [
    &[(0, 0)],
    &[(0, 0), (1, 0)],
    &[(0, 0), (1, 0), (0, 1)],
    &[(0, 0), (1, 0), (0, 1), (-1, 1)],
    &[(0, 0), (1, 0), (1, -1), (0, -1), (-1, 0)],
    &[(0, 0), (1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1)],
];

/// Offset (col, row) -> axial (q, r), odd-r layout.
/// GDScript: `col - (row - (row & 1)) / 2, row`.
#[inline]
pub fn offset_to_axial(col: i32, row: i32) -> (i32, i32) {
    (col - (row - (row & 1)) / 2, row)
}

/// Axial (q, r) -> offset (col, row), odd-r layout.
#[inline]
pub fn axial_to_offset(q: i32, r: i32) -> (i32, i32) {
    (q + (r - (r & 1)) / 2, r)
}

/// Cube distance in hex steps.
#[inline]
pub fn distance(a: (i32, i32), b: (i32, i32)) -> i32 {
    let dq = a.0 - b.0;
    let dr = a.1 - b.1;
    (dq.abs() + (dq + dr).abs() + dr.abs()) / 2
}

/// Distance between two offset coordinates (converted to axial first).
#[inline]
pub fn offset_distance(a: (i32, i32), b: (i32, i32)) -> i32 {
    distance(offset_to_axial(a.0, a.1), offset_to_axial(b.0, b.1))
}

/// Six axial neighbours in `DIRECTIONS` order.
pub fn neighbors(hex: (i32, i32)) -> Vec<(i32, i32)> {
    DIRECTIONS.iter().map(|&(dq, dr)| (hex.0 + dq, hex.1 + dr)).collect()
}

/// Footprint offsets (axial, relative to center). `size` is clamped to 1..=6
/// exactly like `BuildingFootprint.offsets()` / `clampi(size, 1, MAX_SIZE)`.
pub fn footprint_offsets(size: i32) -> Vec<(i32, i32)> {
    let s = size.clamp(1, MAX_FOOTPRINT) as usize;
    SHAPES[s - 1].to_vec()
}

/// Footprint cells in offset coordinates for a center in offset coordinates.
/// Equivalent to `BuildingFootprint.cells(center, size, sector)` for a real
/// sector (which converts center to axial, adds offsets, converts back).
pub fn footprint_cells(center: (i32, i32), size: i32) -> Vec<(i32, i32)> {
    let axial = offset_to_axial(center.0, center.1);
    footprint_offsets(size)
        .into_iter()
        .map(|(dq, dr)| axial_to_offset(axial.0 + dq, axial.1 + dr))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn offset_axial_roundtrip_and_parity() {
        for row in -10..=10 {
            for col in -10..=10 {
                let axial = offset_to_axial(col, row);
                assert_eq!(axial.1, row);
                assert_eq!(axial_to_offset(axial.0, axial.1), (col, row));
                // Odd-r: each row is shifted right by half a hex, i.e. the
                // inverse mapping differs by one column between adjacent rows.
                assert_eq!(axial_to_offset(offset_to_axial(col, row).0, row), (col, row));
            }
        }
    }

    #[test]
    fn cube_distance_known_values() {
        assert_eq!(distance((0, 0), (0, 0)), 0);
        assert_eq!(distance((0, 0), (1, 0)), 1);
        assert_eq!(distance((0, 0), (1, -1)), 1);
        assert_eq!(distance((0, 0), (0, 1)), 1);
        assert_eq!(distance((0, 0), (1, 1)), 2);
        assert_eq!(distance((2, 3), (5, -1)), 4);
        assert_eq!(distance((-3, 2), (4, -5)), distance((4, -5), (-3, 2)));
        // Hex distance is translation invariant.
        assert_eq!(distance((2, 3), (5, -1)), distance((0, 0), (3, -4)));
    }

    #[test]
    fn neighbors_are_adjacent_in_fixed_order() {
        let center = (2, -3);
        let ns = neighbors(center);
        assert_eq!(ns.len(), 6);
        for (i, &(dq, dr)) in DIRECTIONS.iter().enumerate() {
            assert_eq!(ns[i], (center.0 + dq, center.1 + dr));
            assert_eq!(distance(center, ns[i]), 1);
        }
    }

    #[test]
    fn footprint_shapes_match_gdscript() {
        assert_eq!(footprint_offsets(1), vec![(0, 0)]);
        assert_eq!(footprint_offsets(2), vec![(0, 0), (1, 0)]);
        assert_eq!(footprint_offsets(3), vec![(0, 0), (1, 0), (0, 1)]);
        assert_eq!(footprint_offsets(4), vec![(0, 0), (1, 0), (0, 1), (-1, 1)]);
        assert_eq!(
            footprint_offsets(5),
            vec![(0, 0), (1, 0), (1, -1), (0, -1), (-1, 0)]
        );
        assert_eq!(
            footprint_offsets(6),
            vec![(0, 0), (1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1)]
        );
        // size is clamped, not wrapped/rejected.
        assert_eq!(footprint_offsets(0), footprint_offsets(1));
        assert_eq!(footprint_offsets(-7), footprint_offsets(1));
        assert_eq!(footprint_offsets(7), footprint_offsets(6));
        for s in 1..=MAX_FOOTPRINT {
            assert_eq!(footprint_offsets(s).len(), s as usize);
            assert_eq!(footprint_offsets(s)[0], (0, 0));
        }
    }

    #[test]
    fn footprint_cells_match_gdscript_golden() {
        // Golden values from GDScript: HexGrid.offset_to_axial + BuildingFootprint.offsets.
        assert_eq!(footprint_cells((3, 4), 1), vec![(3, 4)]);
        assert_eq!(footprint_cells((3, 4), 2), vec![(3, 4), (4, 4)]);
        assert_eq!(footprint_cells((3, 4), 3), vec![(3, 4), (4, 4), (3, 5)]);
        assert_eq!(
            footprint_cells((3, 4), 4),
            vec![(3, 4), (4, 4), (3, 5), (2, 5)]
        );
        assert_eq!(
            footprint_cells((3, 4), 5),
            vec![(3, 4), (4, 4), (3, 3), (2, 3), (2, 4)]
        );
        assert_eq!(
            footprint_cells((3, 4), 6),
            vec![(3, 4), (4, 4), (3, 3), (2, 3), (2, 4), (2, 5)]
        );
        assert_eq!(
            footprint_cells((-2, 1), 4),
            vec![(-2, 1), (-1, 1), (-1, 2), (-2, 2)]
        );
        // Clamping applies to cells too; center stays first.
        assert_eq!(footprint_cells((3, 4), 0), vec![(3, 4)]);
        assert_eq!(footprint_cells((3, 4), 99), footprint_cells((3, 4), 6));
        for row in -2..=6 {
            for col in -2..=6 {
                for size in 0..=7 {
                    let cells = footprint_cells((col, row), size);
                    assert_eq!(cells[0], (col, row));
                    assert_eq!(cells.len(), footprint_offsets(size).len());
                }
            }
        }
    }
}
