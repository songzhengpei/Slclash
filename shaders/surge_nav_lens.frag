#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uBounds;
uniform float uDpr;
uniform sampler2D uBackdrop;
out vec4 fragColor;

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  // Backdrop textures may span the whole pass, even under a local clip.
  vec2 origin = clamp(uBounds.xy, vec2(0.0), max(uSize - uBounds.zw, vec2(0.0)));
  vec2 halfSize = 0.5 * uBounds.zw / uDpr;
  vec2 p = (pixel - origin) / uDpr - halfSize;
  float radius = min(26.0, min(halfSize.x, halfSize.y));
  vec2 core = halfSize - radius;
  vec2 radial = p - clamp(p, -core, core);
  float distanceFromCore = length(radial);
  float depth = radius - distanceFromCore;
  float shift = 5.5 * (1.0 - smoothstep(0.0, 11.0, depth));
  vec2 samplePixel = pixel - radial / max(distanceFromCore, 0.001) * shift * uDpr;
  vec2 uv = clamp(samplePixel, vec2(0.5), uSize - 0.5) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  fragColor = texture(uBackdrop, uv);
}
