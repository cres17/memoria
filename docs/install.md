# 휴대폰에 설치하기

파일은 모두 [Releases](https://github.com/cres17/memoria/releases/latest)에 있습니다. 스토어를 거치지 않는 설치라 휴대폰이 몇 번 더 확인합니다.

| | 안드로이드 | 아이폰 |
|---|---|---|
| 파일 | `Memoria-Android.apk` | `Memoria-iPhone.ipa` |
| 필요한 것 | 휴대폰만 | 컴퓨터와 Apple ID |
| 쓸 수 있는 기간 | 계속 | 무료 Apple ID는 7일마다 다시 서명 |
| 지원 버전 | Android 7.0 이상 | iOS 15.0 이상 |

## 안드로이드

1. 휴대폰 브라우저로 [Memoria-Android.apk](https://github.com/cres17/memoria/releases/latest/download/Memoria-Android.apk)를 받습니다.
2. 받은 파일을 누릅니다. "출처를 알 수 없는 앱" 안내가 나오면 **설정**으로 들어가 지금 쓰는 브라우저(또는 내 파일)의 설치를 허용하고 돌아옵니다.
3. **설치**를 누릅니다. Play 프로텍트가 처음 보는 앱이라고 알리면 **세부정보 더보기 → 무시하고 설치**를 누릅니다. 글귀는 휴대폰마다 조금씩 다릅니다.

"앱이 설치되지 않았습니다"가 나오면 이미 깔린 메모리아와 서명이 다른 것입니다. 깔린 앱을 지우고 다시 설치하세요. 이때 앱에서 만든 필터와 저장하지 않은 편집도 함께 지워집니다.

## 아이폰

애플은 App Store와 TestFlight 밖에서 받은 앱을 눌러서 바로 설치하게 두지 않습니다. 대신 자기 Apple ID로 앱에 서명하면 자기 아이폰에 설치할 수 있고, 그 일을 해 주는 도구가 있습니다. 모두 애플이나 메모리아가 만든 것이 아닙니다. Apple ID를 넣어야 하므로 설치용 계정을 따로 만들어 쓰기를 권합니다.

### Sideloadly로 설치하기 (맥·윈도우)

1. 컴퓨터에 [Sideloadly](https://sideloadly.io/)를 설치합니다.
2. 컴퓨터로 [Memoria-iPhone.ipa](https://github.com/cres17/memoria/releases/latest/download/Memoria-iPhone.ipa)를 받습니다.
3. 아이폰을 케이블로 연결하고 Sideloadly 창에 IPA 파일을 끌어다 놓은 뒤 Apple ID로 시작합니다.
4. 아이폰에서 **설정 → 일반 → VPN 및 기기 관리**로 들어가 방금 쓴 Apple ID를 신뢰합니다.
5. **설정 → 개인정보 보호 및 보안 → 개발자 모드**를 켜고 아이폰을 다시 시작합니다. 이 항목은 앱을 한 번 설치한 뒤에 나타납니다.

무료 Apple ID로 설치한 앱은 7일이 지나면 열리지 않습니다. 앱을 지우지 말고 같은 파일로 다시 설치하면 만든 필터가 그대로 남습니다. Sideloadly에는 기한 전에 자동으로 다시 서명하는 기능도 있습니다.

### 컴퓨터를 덜 쓰고 싶다면

[SideStore](https://sidestore.io/)는 처음 한 번만 컴퓨터로 설치하고, 그 뒤에는 아이폰에서 IPA를 열고 기한도 늘립니다. 무료 Apple ID로는 SideStore를 포함해 앱 3개까지 설치할 수 있습니다.

### 맥에서 직접 빌드하기

Xcode가 있으면 저장소를 받아 `ios/Runner.xcworkspace`를 열고, **Signing & Capabilities**에서 Team을 자기 Apple ID로, Bundle Identifier를 겹치지 않는 이름으로 바꾼 뒤 연결한 아이폰에서 실행해도 됩니다.

## 새 버전 만들기

`pubspec.yaml`의 `version`을 올리고 같은 숫자로 태그를 밀면 [app-download.yml](../.github/workflows/app-download.yml)이 두 파일을 만들어 Releases에 올립니다.

```bash
git tag app-v1.0.1
git push origin app-v1.0.1
```

안드로이드는 새 버전이 전 버전과 같은 키로 서명돼 있어야 덮어 설치할 수 있습니다. 저장소 시크릿에 `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`를 넣어 두면 그 키를 쓰고, 없으면 빌드마다 바뀌는 임시 키를 씁니다.
