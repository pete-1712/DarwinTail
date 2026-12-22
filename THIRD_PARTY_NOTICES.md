# Third-Party Notices

This repository incorporates and builds upon the following third-party software components.

## 1. Upstream Glide (`glide/`)

- **Source:** https://github.com/wrong-nebula/glide
- **License:** MIT License
- **Copyright:** `Copyright (c) 2026 wrong-nebula`
- **Notice:** Preserved verbatim in root [`LICENSE`](LICENSE) and [`glide/LICENSE`](glide/LICENSE).

## 2. FluidAudio

- **Source:** https://github.com/FluidInference/FluidAudio.git
- **Pinned Version:** `0.18.7` (revision `a4a2679591e9c9c2fa73c417f60c5cdc1930bdfb`, per `glide/Package.resolved`)
- **License:** Apache License, Version 2.0 (see `glide/.build/checkouts/FluidAudio/LICENSE` when SwiftPM dependencies are resolved, or http://www.apache.org/licenses/LICENSE-2.0)

FluidAudio additionally bundles third-party license and attribution notices under `ThirdPartyLicenses/` in the upstream checkout:

- `ThirdPartyLicenses/JapaneseG2P-LICENSE.md` — Japanese text frontend (Kokoro ANE `.japanese`), referencing Misaki (`cutlet.py`, `ja_words.txt`, Apache-2.0) and `num2kana.py` / `polm/cutlet` (MIT).
- `ThirdPartyLicenses/KokoroAneSpanishFrenchG2P-LICENSE.md` — Spanish / French text frontends (Kokoro ANE `.spanish`, `.french`) derived from `ipa-dict` and Misaki English lexicons.
- `ThirdPartyLicenses/LuxTtsEnglishG2P-LICENSE.md` — LuxTTS English G2P resources (`luxtts_en_us_lexicon.tsv.zz`, `luxtts_en_us_g2p_aux.json`); not covered by FluidAudio's Apache-2.0 license alone.
- `ThirdPartyLicenses/NemoTextProcessing-LICENSE.md` — `NemoTextProcessing` prebuilt xcframework (`FluidInference/text-processing-rs`, v0.3.0).
- `ThirdPartyLicenses/fastcluster-LICENSE.md` — `fastcluster` (© 2011 Daniel Müllner; changes from 1.1.24 © Google Inc.).
- `ThirdPartyLicenses/vbx-LICENSE.md` — Apache License, Version 2.0.
- `ThirdPartyLicenses/KokoroANE-v3/NOTICE` — attribution for `mattmireles/kokoro-coreml` (Apache-2.0, revision `a3f1ff27b1d8683efa9976704b46cb1d96da1a4b`), plus `conversion-LICENSE` and `mattmireles-LICENSE`.

> When redistributing compiled binaries containing FluidAudio, include the full Apache-2.0 license text and applicable `ThirdPartyLicenses/` notices for any linked targets/resources.

## 3. Vendored `CFastJPEG` (`glide/Sources/CFastJPEG/`)

- **Location:** `glide/Sources/CFastJPEG/` (`fjpeg_*.c`, `fjpeg_*.S`, `fjpeg_*.h`, `include/`)
- **Provenance / License Status:** **Requires explicit review before binary redistribution.** No separate upstream license file or copyright header is present inside `glide/Sources/CFastJPEG/` in this checkout (upstream `glide` commit `80c1906`). Confirm upstream provenance and include the exact upstream license text (e.g., if derived from MIT-licensed `fastlibjpeg` or another library) before distributing public binaries or source archives.
