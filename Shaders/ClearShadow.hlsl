// The viewport and scissor restrict the far-depth write to one atlas tile.
float4 vertex_main(uint id : SV_VertexID) : SV_Position {
    return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 1.0, 1.0);
}

void fragment_main() {}
