#version 440
// Hintergrund in einem Durchgang: Farbverlauf + zwei weiche, langsam wandernde Lichtflecken (analytisch, ohne Unschärfe-
// Durchgänge). Ersetzt drei überlagerte Vollbild-Ebenen: auf der Mali-G71 der Unterschied zwischen ~30 und 60 fps.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 colTop;
    vec4 colBottom;
    vec4 glow1;     // rgb: Farbe, a: Stärke (folgt der gewählten Kachel)
    vec4 glow2;
    float time;
    float aspect;   // Breite / Höhe
};
void main() {
    vec2 uv = qt_TexCoord0;
    vec3 c = mix(colTop.rgb, colBottom.rgb, smoothstep(0.0, 1.0, uv.y));
    vec2 p1 = vec2(0.28 + 0.10 * sin(time * 0.33), 0.42 + 0.04 * cos(time * 0.21));
    vec2 p2 = vec2(0.74 + 0.04 * cos(time * 0.27), 0.58 + 0.08 * sin(time * 0.24 + 1.3));
    vec2 d1 = (uv - p1) * vec2(aspect, 1.0);
    vec2 d2 = (uv - p2) * vec2(aspect, 1.0);
    // weiche Abklingkurve 1/(1+k*d²)² statt exp(): gleiche Form, aber nur eine Division (exp ist auf der G71 teuer)
    float f1 = 1.0 / (1.0 + dot(d1, d1) * 14.0); f1 *= f1;
    float f2 = 1.0 / (1.0 + dot(d2, d2) * 20.0); f2 *= f2;
    c += glow1.rgb * glow1.a * f1 + glow2.rgb * glow2.a * f2;
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
