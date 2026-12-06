# Нульовий бюджет та реліз
Free baseline: Flutter SDK, Dart, Git, VS Code, Android SDK, JDK, Visual Studio Community if eligible, SQLite, native media APIs, local DSP, procedural templates, GitHub repository, GitHub Pages for static privacy/help site. No VPS, paid domain, Firebase, cloud LLM, paid stock, ads SDK, subscription requirement. Use physical Android instead of emulator on 8GB. Internet/electricity/storage and hardware access are not zero-cost guarantees.
Windows: flutter build windows; package with free installer candidate Inno Setup after checking terms. Choose directory, shortcuts, uninstall, preserve projects, no admin unless needed. Unsigned installer may show SmartScreen; no free guaranteed trusted signing. Verify LTSC 2019 build 17763 support with actual dependencies; if blocked pin compatible toolchain or report unsupported, not bypass security.
Android: flutter build apk for sideload, flutter build appbundle for Play. Keep upload key offline, backup encrypted, Play App Signing, target API and native 16KB page size requirements verify at submission. New personal accounts may require closed testing and identity/device verification; recruit testers, verify current Console rules. No broad file permission. Store listing screenshots, privacy policy, data safety, content rating, support contact, app access instructions.
iOS: Xcode on macOS required for native build/signing; Windows alone cannot complete it. Free public GitHub Actions macOS runner may help if code can be public and quota/terms allow; private runner quota limited, do not expose secrets to forks. Alternatively borrow Mac. Real iPhone test and signing/provisioning required. TestFlight and App Store Connect, privacy labels, required reason APIs/privacy manifests, export compliance, review notes. Verify current requirements before submission. Apple standard membership historically $99/year, Google Play $25 one-time; confirm regional taxes and current fees. No purchase until approval. Free CI not guaranteed indefinitely.
Licenses: Flutter BSD-3-Clause; SQLite public domain; candidate packages verify SPDX and actual versions. FFmpeg default LGPL but build flags and external libraries can change license; avoid --enable-gpl, --enable-nonfree, libx264/libx265 in proposed proprietary distribution unless legal architecture approved. Prefer OS codecs; patent obligations may still apply. Audit binary redistribution, notices, source/relink obligations, App Store compatibility. whisper.cpp and model weights audited separately; no unverified models. Font OFL notice, original assets, stock provenance if added. Generate SBOM and THIRD_PARTY_NOTICES before release. No legal guarantee. User must own rights to imported music; do not ship copyrighted demo tracks. No telemetry; privacy policy must match actual network behavior. No backend required.
## References (official starting points)
https://docs.flutter.dev/reference/supported-platforms
https://docs.flutter.dev/resources/faq
https://docs.flutter.dev/deployment/android
https://docs.flutter.dev/deployment/ios
https://github.com/FFmpeg/FFmpeg/blob/master/LICENSE.md
https://ffmpeg.org/legal.html
https://github.com/ggml-org/whisper.cpp
https://developer.apple.com/programs/
https://support.google.com/googleplay/android-developer/
https://docs.github.com/en/billing
Only Flutter support/FAQ/deployment and FFmpeg license were checked in this planning turn; other URLs are verification targets, not verified current policies.

Вбудовані шрифти (2026-12-06): Inter, Montserrat, Oswald, Playfair Display, Rubik, Unbounded, Lora, Caveat — SIL Open Font License 1.1, файли з npm-пакетів @expo-google-fonts (MIT для обгорток, OFL для шрифтів). Повні тексти ліцензій з рядками авторських прав — `apps/studio/assets/fonts/*/OFL.txt`, показуються в застосунку на сторінці ліцензій. Шрифти не змінювались, тому зарезервовані назви (Lora, Playfair Display) використовуються законно.
