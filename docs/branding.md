# Memoria 로고와 앱 아이콘

선택된 로고는 어두운 필름 프레임과 주황빛 아날로그 노출 질감을 결합한 디자인입니다.

![Memoria](../assets/icons/memoria-mark.png)

- 원본: `assets/icons/memoria-mark.png`. 바깥 배경과 필름 구멍이 투명한 PNG이며, 선택한 이미지와 동일한 파일입니다.
- 인앱: `MemoriaLogo` 위젯을 시작 화면에 씁니다. 홈에는 글자 로고만 둡니다. 원본은 커서 앱에 넣지 않고, 작게 줄인 `assets/icons/memoria-logo.png`만 넣습니다.
- 글자 로고: `assets/icons/memoria-wordmark-source.png`. 직접 찍은 거리와 전깃줄 사진을 앱의 Chocolate HC 필터로 현상하고 Memoria 글자(Figtree Black) 모양으로 오려 낸 것입니다. 배경은 투명합니다. 앱에는 줄인 `memoria-wordmark.png`만 넣습니다.
- 색: 로고의 먹색 필름과 주황빛을 앱 화면의 기본 색으로 씁니다. 값은 [DESIGN.md](../DESIGN.md)에 있습니다.
- iOS: 1024px 두 장에서 Xcode가 모든 크기를 만듭니다. 아이폰의 기본 아이콘은 투명을 지원하지 않아 흰 바탕에 두고, 어두운 모드 아이콘(iOS 18부터)은 투명하게 내보내 시스템 바탕이 비치게 합니다. 시작 화면 로고도 투명합니다.
- Android: adaptive icon은 흰 바탕에 로고를 올립니다. 바탕을 투명하게 두면 홈 화면이 검게 채우는 것을 Android 14와 16 에뮬레이터에서 확인했습니다. Android 7 이하의 아이콘은 투명합니다. 로고는 108dp 중 가운데 안전 영역에 맞춥니다. Android 12 시작 화면에도 같은 로고를 사용합니다.
- 웹·Windows: favicon, 일반 PWA 아이콘, ICO 파일은 배경이 투명합니다. 기기가 모양대로 자르는 maskable PWA 아이콘만 흰 바탕입니다.
- README: 같은 투명 원본을 상대 경로로 참조합니다.

## 다시 생성하기

Python 3와 Pillow가 설치된 환경에서 저장소 루트의 다음 명령을 실행합니다.

```sh
python3 tool/generate_brand_assets.py
```

생성기는 원본 그림을 다시 그리지 않고 크기·여백·플랫폼 배경과 마스크만 내보냅니다. 생성된 플랫폼 파일도 저장소에 함께 보관합니다.
