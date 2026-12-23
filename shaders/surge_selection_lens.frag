#include <flutter/runtime_effect.glsl>

// Impeller supplies the backdrop dimensions and sampler.
uniform vec2 uTextureSize;
uniform vec4 uBounds;
uniform float uDpr;
uniform float uRadius;
uniform vec4 uFilm;
uniform float uDark;
uniform float uPosition;
uniform vec2 uPassOrigin;
uniform vec2 uScreenSize;
uniform float uLightModeThumb;
uniform float uNavigationLimit;
uniform sampler2D uBackdrop;
out vec4 fragColor;

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  // Keep the light in display coordinates. Only sampling and the surface
  // normal use the local origin of an offscreen stretch pass.
  bool fullScreen = all(lessThan(abs(uTextureSize - uScreenSize), vec2(0.5)));
  vec2 topLeft = uBounds.xy - (fullScreen ? vec2(0.0) : uPassOrigin);
  vec2 origin = clamp(topLeft, vec2(0.0), max(uTextureSize - uBounds.zw, vec2(0.0)));
  vec2 halfSize = uBounds.zw * (0.5 / uDpr);
  vec2 p = (pixel - origin) / uDpr - halfSize;
  float radius = min(uRadius, min(halfSize.x, halfSize.y));
  vec2 core = halfSize - radius;
  vec2 delta = p - clamp(p, -core, core);
  float d = length(delta);
  vec2 normal = delta / max(0.001, d);
  float depth = max(0.0, radius - d);

  // A narrow curved shoulder bends the sample inward. Both the displacement
  // and its slope reach zero before the flat reading area begins.
  bool nav = uNavigationLimit > 0.0;
  float band = min(radius * 0.42, nav ? 4.5 : 7.0);
  float bend = 1.0 - smoothstep(0.0, band, depth);
  vec2 samplePx = pixel - normal * ((nav ? 0.32 : 0.42) * band * bend * uDpr);
  vec2 uv = clamp(samplePx, vec2(0.5), uTextureSize - 0.5) / uTextureSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  vec4 sampleColor = texture(uBackdrop, uv);
  vec3 color = mix(sampleColor.rgb, uFilm.rgb * sampleColor.a,
                   uFilm.a * (1.0 - (nav ? 0.32 : 0.66) * bend));

  // A fixed light over the display travels across the curved surface as
  // the selection slides. The shoulder facing away catches less light.
  vec2 light = normalize(vec2(-0.30 - 0.42 * uPosition, -1.0));
  float facing = dot(normal, light);
  float x = p.x / halfSize.x + 0.55 * uPosition;
  float aperture = 1.0 - smoothstep(0.0, 1.12, abs(x));
  float spec = pow(max(0.0, facing), 3.0) * (0.28 + 0.72 * aperture);
  float rim = 1.0 - smoothstep(0.0, nav ? 0.9 : 1.25, depth);
  float shade = max(0.0, -facing) * bend;
  float attenuation = (0.023 * bend + 0.040 * rim + 0.045 * shade) * (1.0 - 0.48 * uDark);
  // Only soften the underside of the dashboard thumb. Side refraction and
  // the fixed sky reflection are shared with the navigation selection.
  if (uLightModeThumb > 0.5) {
    attenuation *= 1.0 - (2.0 / 3.0) * smoothstep(0.0, 1.0, normal.y);
  }
  color *= 1.0 - attenuation;
  if (nav) {
    // A continuous contact line on the sheltered side; only the facing
    // shoulder catches the sky. No fixed corner lights or white outline.
    color *= 1.0 - (0.06 + 0.04 * uDark) * rim * (1.0 - spec);
    float reflected = (0.055 * bend + 0.195 * rim) * spec;
    color = mix(color, vec3(sampleColor.a), reflected * (1.0 - 0.39 * uDark));
    // Bound moving content as well as the empty base. The foreground is
    // corrected against this same channel bound in _BasePalette.
    vec3 limit = vec3(uNavigationLimit * sampleColor.a);
    color = (uDark > 0.5) ? min(color, limit) : max(color, limit);
  } else {
    float reflected = (0.075 * bend + 0.32 * rim) * spec + 0.055 * rim * max(0.0, -facing);
    color = mix(color, vec3(sampleColor.a), reflected * (1.0 - 0.61 * uDark));
  }
  fragColor = vec4(color, sampleColor.a);
}
