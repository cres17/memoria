part of 'create_filter_page.dart';

// 만드는 단계, 톤 설명, 필터 이름 제안에 쓰는 문구.

String _stageLabel(String stage, String lang) {
  const ko = {
    'style_loading': '이미지를 불러오는 중...',
    'style_analyze': '톤을 모으는 중...',
    'lut_build': 'LUT를 생성하는 중...',
    'pair_loading': '보정 전·후 사진을 불러오는 중...',
    'pair_analyze': '편집 차이를 분석하는 중...',
    'global_fit': '전역 변환을 맞추는 중...',
    'residual_fit': '잔차 LUT를 맞추는 중...',
    'lut_encode': 'LUT를 인코딩하는 중...',
    'thumbnail': '썸네일을 생성하는 중...',
    'saving': '저장하는 중...',
  };
  const en = {
    'style_loading': 'Loading image...',
    'style_analyze': 'Collecting tone...',
    'lut_build': 'Building LUT...',
    'pair_loading': 'Loading before/after...',
    'pair_analyze': 'Analyzing edit pair...',
    'global_fit': 'Fitting global transform...',
    'residual_fit': 'Fitting residual LUT...',
    'lut_encode': 'Encoding LUT...',
    'thumbnail': 'Generating thumbnail...',
    'saving': 'Saving...',
  };
  return (lang == 'en' ? en[stage] : ko[stage]) ?? stage;
}

String _toneLabel(ToneTag tag, String lang) {
  final (ko, en) = switch (tag) {
    ToneTag.mono => ('흑백', 'Black & white'),
    ToneTag.sepia => ('단색조', 'Single tint'),
    ToneTag.dark => ('어둡게', 'Darker'),
    ToneTag.bright => ('밝게', 'Brighter'),
    ToneTag.warm => ('따뜻하게', 'Warmer'),
    ToneTag.cool => ('차갑게', 'Cooler'),
    ToneTag.green => ('초록빛', 'Greener'),
    ToneTag.pink => ('분홍빛', 'Pinker'),
    ToneTag.faded => ('암부 들뜨게', 'Faded blacks'),
    ToneTag.contrast => ('대비 강하게', 'More contrast'),
    ToneTag.soft => ('대비 부드럽게', 'Softer contrast'),
    ToneTag.vivid => ('색 진하게', 'Richer color'),
    ToneTag.muted => ('색 옅게', 'Muted color'),
    ToneTag.tealOrange => ('청록과 주황', 'Teal & orange'),
    ToneTag.moody => ('푸른 그림자', 'Blue shadows'),
    ToneTag.natural => ('원본에 가깝게', 'Close to original'),
  };
  return lang == 'en' ? en : ko;
}

/// 위에서부터 처음 맞는 것을 이름으로 권한다.
const _nameRules = <(Set<ToneTag>, String, String)>[
  ({ToneTag.mono}, '모노 필름', 'Mono Film'),
  ({ToneTag.sepia}, '세피아 필름', 'Sepia Film'),
  ({ToneTag.faded, ToneTag.warm}, '필름 빈티지', 'Vintage Film'),
  ({ToneTag.faded}, '페이드 필름', 'Faded Film'),
  ({ToneTag.dark, ToneTag.tealOrange}, '시네마 톤', 'Cinema Tone'),
  ({ToneTag.dark, ToneTag.cool}, '딥 블루', 'Deep Blue'),
  ({ToneTag.dark, ToneTag.warm}, '앤틱 브라운', 'Antique Brown'),
  ({ToneTag.dark, ToneTag.green}, '딥 포레스트', 'Deep Forest'),
  ({ToneTag.dark}, '다크 무드', 'Dark Mood'),
  ({ToneTag.bright, ToneTag.cool}, '클리어 스카이', 'Clear Sky'),
  ({ToneTag.bright, ToneTag.warm}, '선셋 골드', 'Sunset Gold'),
  ({ToneTag.bright}, '라이트 톤', 'Light Tone'),
  ({ToneTag.tealOrange}, '틸 앤 오렌지', 'Teal & Orange'),
  ({ToneTag.pink}, '핑크 무드', 'Pink Mood'),
  ({ToneTag.green}, '그린 무드', 'Green Mood'),
  ({ToneTag.warm}, '웜 필름', 'Warm Film'),
  ({ToneTag.cool}, '쿨 브리즈', 'Cool Breeze'),
  ({ToneTag.moody}, '무디 톤', 'Moody Tone'),
  ({ToneTag.vivid}, '비비드 톤', 'Vivid Tone'),
  ({ToneTag.muted}, '소프트 톤', 'Soft Tone'),
  (<ToneTag>{}, '내추럴 톤', 'Natural Tone'),
];

String _suggestName(List<ToneTag> tags, String lang) {
  if (tags.isEmpty) return '';
  final (_, ko, en) =
      _nameRules.firstWhere((rule) => tags.toSet().containsAll(rule.$1));
  return lang == 'en' ? en : ko;
}
