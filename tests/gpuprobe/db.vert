#version 450
layout(set=1, binding=0) uniform U { vec4 off; } u;
layout(location=0) out vec2 uv;
void main(){
  vec2 p[3]=vec2[](vec2(0.0,-0.01),vec2(0.01,0.01),vec2(-0.01,0.01));
  uv=p[gl_VertexIndex]*50.0+0.5;
  gl_Position=vec4(p[gl_VertexIndex]+u.off.xy,0,1);
}
