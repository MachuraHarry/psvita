#version 450
layout(set=2, binding=0) uniform sampler2D t;
layout(set=3, binding=0) uniform C { vec4 col; } c;
layout(location=0) in vec2 uv; layout(location=0) out vec4 o;
void main(){ o=c.col*texture(t,uv); }
