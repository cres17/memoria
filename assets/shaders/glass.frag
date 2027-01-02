#include <flutter/runtime_effect.glsl>

// 사진 위에 떠 있는 유리 단추. 뒤의 사진이 둘레에서 굴절돼 말려 보이고, 빛이 안에서 천천히
// 흐른다. 단추 뒤의 사진을 그대로 받아 그리므로 화면 전체를 흐리지 않는다.
precision highp float;

uniform sampler2D uBefore;   // 지금까지 보이던 사진
uniform sampler2D uAfter;    // 아래에서부터 물드는 사진
uniform sampler2D uSoftBefore;  // 위 두 사진을 미리 흐린 것
uniform sampler2D uSoftAfter;

uniform vec2 uSize;          // 단추의 크기(논리 픽셀)
uniform vec2 uPhoto;         // 사진 칸의 크기
uniform vec2 uOffset;        // 사진 칸에서 단추의 왼쪽 위
uniform vec2 uImage;         // 사진 파일의 크기
uniform float uRisen;        // 물든 높이 0~1
uniform float uTime;         // 흐르는 빛의 각도
uniform vec2 uFinger;
uniform float uPress;        // 눌린 정도 0~1
uniform vec4 uTint;          // 유리에 섞는 색과 그 비율

out vec4 fragColor;

// p: 단추 안의 점, 단위는 모두 논리 픽셀
float capsule(vec2 p, vec2 size) {
  vec2 q = abs(p - size * 0.5) - size * 0.5 + size.y * 0.5;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - size.y * 0.5;
}
vec3 photoAt(vec2 at) {
  // 사진은 칸을 꽉 채우게 잘려 있다
  vec2 s = uPhoto / uImage; float k = max(s.x, s.y);
  vec2 uv = ((at - uPhoto * 0.5) / k) / uImage + 0.5;
  uv = clamp(uv, 0.002, 0.998);
  vec3 under = texture(uBefore, uv).rgb, over = texture(uAfter, uv).rgb;
  return mix(under, over, step(uPhoto.y * (1.0 - uRisen), at.y));
}
vec3 softAt(vec2 at) {
  float k = max(uPhoto.x / uImage.x, uPhoto.y / uImage.y);
  vec2 uv = clamp(((at - uPhoto * 0.5) / k) / uImage + 0.5, 0.002, 0.998);
  return mix(texture(uSoftBefore, uv).rgb, texture(uSoftAfter, uv).rgb, smoothstep(-8.0, 8.0, at.y - uPhoto.y * (1.0 - uRisen)));
}
vec4 glass(vec2 p) {
  float sd = capsule(p, uSize);
  vec2 e = vec2(0.5, 0.0);
  vec2 n = normalize(vec2(capsule(p + e.xy, uSize) - capsule(p - e.xy, uSize), capsule(p + e.yx, uSize) - capsule(p - e.yx, uSize)) + 1e-5);
  float inside = -sd, rim = 17.0;
  // 가장자리로 갈수록 두껍게 휘는 볼록한 유리. 빛이 안쪽으로 꺾여 둘레의 그림이 말려 보인다.
  float t = clamp(1.0 - inside / rim, 0.0, 1.0);
  float bend = t * t * t * 30.0;
  vec2 center = uSize * 0.5;
  vec2 base = uOffset + center + (p - center) * 0.95;
  // 가운데는 뿌옇게, 둘레는 또렷하게 비친다. 둘레에서는 색마다 조금 다르게 꺾인다.
  vec3 crisp = vec3(photoAt(base - n * bend * 0.92).r, photoAt(base - n * bend).g, photoAt(base - n * bend * 1.08).b);
  vec3 c = mix(softAt(base - n * bend), crisp, t * t * 0.7);
  // 글자가 읽히도록 밝기를 모으고, 유리에 색을 조금 섞는다.
  float l = dot(c, vec3(0.299, 0.587, 0.114));
  c = mix(vec3(l), c, 1.25) + (0.66 - l) * 0.5;
  c = mix(c, uTint.rgb, uTint.a * (1.0 - t * 0.55));
  // 안에서 천천히 흐르는 빛. 누르면 손가락으로 모인다.
  vec2 drift = center + vec2(sin(uTime) * uSize.x * 0.46, cos(uTime) * uSize.y * 0.5);
  vec2 light = mix(drift, uFinger, uPress * 0.9);
  float glow = exp(-dot(p - light, p - light) / (2.0 * pow(uSize.x * mix(0.17, 0.2, uPress), 2.0)));
  c += vec3(1.0, 0.80, 0.55) * glow * mix(0.20, 0.42, uPress);
  // 위쪽 왼편과 아래쪽 오른편 테두리에 맺히는 빛
  float edge = smoothstep(2.2, 0.0, abs(inside - 1.1));
  float facing = dot(n, normalize(vec2(-0.55 + 0.25 * sin(uTime), -0.83)));
  c += edge * (0.85 * pow(max(facing, 0.0), 1.6) + 0.50 * pow(max(-facing, 0.0), 2.4) + 0.10);
  c += smoothstep(9.0, 0.0, inside) * 0.10 * max(facing, 0.0);
  c -= smoothstep(14.0, 0.0, inside) * 0.10 * max(-facing, 0.0);
  float a = clamp(0.5 - sd, 0.0, 1.0);
  return vec4(clamp(c, 0.0, 1.0) * a, a);
}

void main() {
  fragColor = glass(FlutterFragCoord().xy);
}
