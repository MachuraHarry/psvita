#version 440
// Lesbarkeits-Verlauf über dem Spielbild in einem Durchgang: links dunkel (Titel, Knöpfe), oben leicht, unten stark
// (Kartenreihe). Ersetzt zwei überlagerte Vollbild-Verläufe.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;      // Farbe des Verlaufs (warmes Schwarz)
};
void main() {
    vec2 uv = qt_TexCoord0;
    float left = mix(0.88, 0.15, smoothstep(0.0, 0.75, uv.x));
    float top = 0.55 * (1.0 - smoothstep(0.0, 0.30, uv.y));
    float bottom = 0.92 * smoothstep(0.62, 1.0, uv.y);
    float a = 1.0 - (1.0 - left) * (1.0 - top) * (1.0 - bottom);   // Deckkraft der drei Verläufe zusammen
    fragColor = vec4(tint.rgb * a, a) * qt_Opacity;                 // (vormultipliziert)
}
