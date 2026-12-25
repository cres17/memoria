import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'color_profile.dart';

/// 사진 파일을 편집에 쓸 화소로 연다. 회전 정보와 색 프로필까지 반영하며, 읽을 수 없으면 null이다.
///
/// 아이폰은 사진을 Display P3로 저장한다. 프로필을 무시하고 읽으면 색이 바래고, 저장한 사진에도
/// 바랜 색이 그대로 남는다. 앱의 계산은 모두 sRGB라서 여는 순간 한 번 바꿔 둔다.
img.Image? decodePhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  return decoded == null ? null : img.bakeOrientation(convertToSrgb(decoded));
}

/// 다른 색 공간으로 저장된 사진을 sRGB로 바꾼다. 프로필이 없거나 이미 sRGB면 그대로 돌려준다.
img.Image convertToSrgb(img.Image image) {
  final icc = image.iccProfile;
  final profile = icc == null ? null : ColorProfile.parse(icc.decompressed());
  if (profile == null || profile.isSrgb || image.numChannels < 3) return image;

  // 팔레트나 16비트 PNG는 화소 배치가 달라 8비트로 펼친 뒤 바꾼다.
  final out = image.format == img.Format.uint8 && !image.hasPalette
      ? image
      : image.convert(format: img.Format.uint8, numChannels: 4);
  profile.convert(out.toUint8List(), channels: out.numChannels);
  out.iccProfile = null;
  return out;
}
