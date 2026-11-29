#version 440
// Spielmotiv mit dem Lesbarkeits-Verlauf im selben Durchgang (Bild lesen + abdunkeln): eine Vollbild-Ebene statt zwei.
// Zuschnitt wie PreserveAspectCrop über crop (Skalierung, Versatz in Texturkoordinaten).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;
    vec4 crop;      // xy: Skalierung, zw: Versatz
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec2 uv = qt_TexCoord0;
    vec3 img = texture(source, uv * crop.xy + crop.zw).rgb;
    float left = mix(0.88, 0.15, smoothstep(0.0, 0.75, uv.x));
    float top = 0.55 * (1.0 - smoothstep(0.0, 0.30, uv.y));
    float bottom = 0.92 * smoothstep(0.62, 1.0, uv.y);
    float a = 1.0 - (1.0 - left) * (1.0 - top) * (1.0 - bottom);
    fragColor = vec4(mix(img, tint.rgb, a), 1.0) * qt_Opacity;
}
