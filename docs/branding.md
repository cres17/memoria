# Memoria 로고와 앱 아이콘

선택된 로고는 어두운 필름 프레임과 주황빛 아날로그 노출 질감을 결합한 디자인입니다.

![Memoria](../assets/icons/memoria-mark.png)

- 원본: `assets/icons/memoria-mark.png`. 바깥 배경과 필름 구멍이 투명한 PNG이며, 선택한 이미지와 동일한 파일입니다.
- 인앱: `MemoriaLogo` 위젯을 시작 화면과 홈의 앱 이름 옆에 씁니다. 원본은 커서 앱에 넣지 않고, 작게 줄인 `assets/icons/memoria-logo.png`만 넣습니다.
- 색: 로고의 먹색 필름과 주황빛을 앱 화면의 기본 색으로 씁니다. 값은 [DESIGN.md](../DESIGN.md)에 있습니다.
- iOS: iPhone·iPad·App Store용 모든 크기를 내보냅니다. 아이폰 앱 아이콘은 투명을 지원하지 않아서, 배경색을 따로 두지 않고 필름이 아이콘 끝까지 이어지게 그립니다. 시작 화면 로고는 투명을 유지합니다.
- Android: adaptive icon은 필름 질감(`ic_launcher_film`)을 배경층으로, 로고를 앞층으로 씁니다. 로고는 108dp 중 가운데 안전 영역에 맞춥니다. Android 7 이하의 일반·원형 아이콘은 배경이 투명합니다. Android 12 시작 화면에도 같은 로고를 사용합니다.
- 웹·Windows: favicon, 일반 PWA 아이콘, ICO 파일은 배경이 투명합니다. maskable PWA 아이콘만 필름이 끝까지 이어집니다.
- README: 같은 투명 원본을 상대 경로로 참조합니다.

## 다시 생성하기

Python 3와 Pillow가 설치된 환경에서 저장소 루트의 다음 명령을 실행합니다.

```sh
python3 tool/generate_brand_assets.py
```

생성기는 원본 그림을 다시 그리지 않고 크기·여백·플랫폼 배경과 마스크만 내보냅니다. 생성된 플랫폼 파일도 저장소에 함께 보관합니다.
