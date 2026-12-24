// TENSOR: the user data of a graphics stage, read the way the translations read it on NVIDIA.
//
// NVIDIA's driver returns stale values for root constants that a program of a mesh-shader pipeline reads at a
// row its code names. Seen in pixel programs, as objects drawn black or flashing; a mesh program would take
// another draw's tables or pack size. The same rows read at an unknown row are always right. So the host sets
// one more dword to 0 (larp_shader::emit::USER_ZERO, "Other(266)" in the log's interface line), and every other
// read adds it to its row, which the driver then cannot know when it compiles the program.
//
// For programs whose console user data ends at dword 16: the zero is dword 17, the first after it
// (crates/larp-gpu/src/shader_replace.rs ZERO_DWORD, which refuses the replacement if it is not there).
cbuffer UserData : register(b0, space0)
{
    uint4 ud[5];
};

// Dwords 4 * row to 4 * row + 3 of the console's user data.
uint4 user_row(uint row)
{
    return ud[row + ud[4].y];
}
