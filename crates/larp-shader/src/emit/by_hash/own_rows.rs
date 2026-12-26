// The entries of `by_hash::OWN_ROWS`: data only, read by the code there (which says what an entry means); not part of
// the translator's identity (`crate::sources`): each program's cache key takes what applies to it
// (`crate::emit::rules_for`).
//
// All are mesh programs of people, bodies and clothes. Their table is a person's record: rows of 16 bytes from byte 784
// on, eight in a row for the eight parts, and the part is min(7, a byte of the vertex's colour), so none is past the
// last. With the choices taken out by hand a GTX 1650 drew c3ba22ec in 0.130 ms a frame in place of 0.196, 41b1fbed in
// 0.057 (0.074), 3595cb5d in 0.072 (0.084), ef540905 in 0.108 (0.119) and 235e5686 in 0.062 (0.071); the others were
// not in view.
&[
    0x093c_6454_6c55_554e, 0x235e_5686_9c1e_a883, 0x3595_cb5d_0495_7f19, 0x41b1_fbed_3ee9_b8ff,
    0x4ee6_e34d_8e00_8c63, 0xc3ba_22ec_6fc5_dd4a, 0xe4cb_62d9_6e50_bf06, 0xef54_0905_3e14_aa82,
]
