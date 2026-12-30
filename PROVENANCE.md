# Where the files of this kit come from

This file lists every part of the kit and of the build, with its origin and its licence. Written on 2026-12-26, changed on 2026-12-29
before publication.

## In short

- **Our own work is under the MIT licence** in `LICENSE`. It was written for this port and for a sister port of another game that shares
  the app's general parts, with Claude, an AI model made by Anthropic.
- **Part of the kit was rewritten from the work of [ibuhs](https://github.com/ibuhs), and some of it still resembles that work.** That
  work has no licence. We have no permission from ibuhs, and our MIT licence does not cover this part. The files are listed in the next section.
  It will be removed if ibuhs asks.
- **Two licence texts of other projects are included** (`third-party/`), because the app shows them.
- **Nothing of the game is here:** no disc file, no program code of the game, no disassembly, no translated code, no app.
- **The build downloads two things that are not in the kit:** the official ReXGlue SDK, and ibuhs's iOS runtime package from ibuhs's own
  repository. Parts of that package have no licence. See "Used by the build, not included".

## What comes from ibuhs

ibuhs published iPhone ports of other Xbox 360 games made with the same tools:

- [ibuhs/BatmanACiOS](https://github.com/ibuhs/BatmanACiOS)
- [ibuhs/SpecOpsiOS](https://github.com/ibuhs/SpecOpsiOS)
- [ibuhs/ac3ios](https://github.com/ibuhs/ac3ios)

They are public but carry no licence. ibuhs was asked for one on 2026-12-25
([issue 1 of BatmanACiOS](https://github.com/ibuhs/BatmanACiOS/issues/1)) and had not answered by 2026-12-29. No answer is not
permission, and we do not claim any. **If ibuhs wants this part gone, an issue in this repository or an answer there is enough, and it
will be taken down.**

The first private versions of this port contained files copied or adapted from those repositories. Those files, or those parts, were deleted and written
again before this kit was made, from a written description of what each file has to do. The description was made by reading the old
files. The writing was done without opening them. No file in this kit is a plain copy of one of ibuhs's.

**That did not make every file independent.** Two later reviews compared the new files with the old ones and found that several still
follow them in structure, order of work, timings or wording, because the description had followed them too closely. A second rewrite of those
files was not done. This is the list:

| File in this kit | Rewritten from ibuhs's | After the reviews |
|---|---|---|
| `ios-app/main.mm` | `ios-app/main.mm` | the part that starts the game still resembles it |
| `ios-app/overlay_view.h`, `ios-app/overlay_view.mm` | `ios-app/game_overlay.h`, `.mm` | the display of shader progress still resembles it; the text entry part is ours |
| `ios-app/gpu_hold.mm`, the first comment of `ios-app/gpu_hold.h` | `ios-app/guest_hooks.mm` (ac3ios), `metal-driver/metal_driver.mm` | still resembles it |
| `ios-app/remoteio.mm` | `ios-app/remoteio.mm` | still resembles it |
| `ios-app/cpu_log.h` | `ios-app/cpu_report.h` | still resembles it |
| `ios-app/metal_options.h` | `renderer_options.h` | still resembles it |
| `ios-app/Info.plist.in` | `ios-app/Info.plist.in` | still resembles it; mostly Apple's keys |
| `ios-app/CMakeLists.txt`, `ios-cpu/CMakeLists.txt` | the files of the same name | still resemble them |
| `game_fixes.cpp`: the class `PollingPause` and the hook on `sub_82457560` | `game_fixes.cpp` | still resemble it; the other hooks are ours |
| `linux-app/input_script.cpp` | `mac-app/input_script.cpp` | still resembles it, and its script words are partly the same |
| `ios-app/controllers.mm`: the driver module near the end and two observer registrations | `ios-app/remoteio.mm` | small resemblance; the rest is ours |
| `ios-app/metal_driver.h`, `stage.py`, `linux-app/test_stats.cpp` (its first comment) | `ios-app/game_overlay.mm`, `stage.py`, `ios-app/remoteio.mm` | small resemblance |
| `ios-app/disc_check.cpp`, `tools/check_disc.py` | `tools/verify_disc.py` | rewritten; the reviews did not send them back |
| `tools/package_ipa.py` | `ci/package.py` (ac3ios) | rewritten; the reviews did not send it back |
| `linux-app/main.cpp`, `linux-app/CMakeLists.txt` | `mac-app/main.cpp`, `mac-app/CMakeLists.txt` | rewritten; the reviews did not send them back |
| `viva_manifest.toml`, `disc-manifest.json` | the files for the same purpose | rewritten; the reviews did not send them back |

These also follow ibuhs's projects: the names of the folders `ios-app` and `ios-cpu` and of several files; the build variable
`REXGLUE_IOS_SOURCE` and the pattern of the other variables and targets in the two iOS `CMakeLists.txt`; and the general plan of the sound driver.
The names of the graphics driver's functions are fixed by the runtime package.

Everything else in the kit is ours.

As a further check, a script counts, for every file of the kit, the lines of more than 12 characters that also occur anywhere in those
three repositories (211 text files; `ac3ios` at commit eca23a9), ignoring spacing. It was run again for this version. Include lines count
too. **A low number does not prove independence, and a high one does not prove copying.** For files above 15% the last column says what
the shared lines are.

| File | Shared lines | What the shared lines are |
|---|---|---|
| .gitignore | 0% (0 of 1) | - |
| LICENSE | 0% (0 of 24) | - |
| README.md | 1% (2 of 183) | not listed (15% or less) |
| build_ipa.sh | 1% (1 of 84) | not listed (15% or less) |
| disc-manifest.json | 0% (0 of 5) | - |
| game_fixes.cpp | 6% (9 of 152) | not listed (15% or less) |
| game_fixes.h | 18% (3 of 17) | Three include lines of the C++ standard library |
| stage.py | 6% (4 of 71) | not listed (15% or less) |
| viva_manifest.toml | 21% (5 of 24) | Four keys with values fixed by ReXGlue's manifest format and this layout of folders (`sdk_version`, `game_root`, `file_path`, `out_directory_path`) and the table name `[[entrypoint.midasm_hook]]` |
| ios-app/CMakeLists.txt | 3% (4 of 124) | not listed (15% or less) |
| ios-app/Info.plist.in | 18% (6 of 33) | The XML and DOCTYPE lines, `<plist version="1.0">` and three of Apple's key names |
| ios-app/controllers.h | 7% (3 of 41) | not listed (15% or less) |
| ios-app/controllers.mm | 13% (26 of 203) | not listed (15% or less) |
| ios-app/cpu_log.h | 10% (7 of 71) | not listed (15% or less) |
| ios-app/disc_check.cpp | 7% (14 of 210) | not listed (15% or less) |
| ios-app/disc_check.h | 12% (2 of 16) | not listed (15% or less) |
| ios-app/gpu_hold.h | 6% (1 of 16) | not listed (15% or less) |
| ios-app/gpu_hold.mm | 11% (6 of 53) | not listed (15% or less) |
| ios-app/icon.py | 9% (3 of 34) | not listed (15% or less) |
| ios-app/main.mm | 12% (20 of 161) | not listed (15% or less) |
| ios-app/menu_list.h | 5% (1 of 19) | not listed (15% or less) |
| ios-app/menu_list.mm | 3% (5 of 149) | not listed (15% or less) |
| ios-app/metal_driver.h | 13% (4 of 30) | not listed (15% or less) |
| ios-app/metal_options.h | 10% (2 of 21) | not listed (15% or less) |
| ios-app/overlay_view.h | 30% (3 of 10) | The UIKit import and the two lines that declare `rex::gpu::IGraphicsSystem` |
| ios-app/overlay_view.mm | 9% (28 of 297) | not listed (15% or less) |
| ios-app/pad_input.h | 8% (13 of 173) | not listed (15% or less) |
| ios-app/preferences.h | 5% (1 of 19) | not listed (15% or less) |
| ios-app/remoteio.mm | 17% (42 of 241) | 21 include lines; 21 lines fixed by ReXGlue's driver and module interfaces or by Apple's API |
| ios-app/start_screen.h | 17% (1 of 6) | One include line |
| ios-app/start_screen.mm | 5% (9 of 182) | not listed (15% or less) |
| ios-app/text_entry.cpp | 8% (3 of 39) | not listed (15% or less) |
| ios-app/text_entry.h | 5% (5 of 103) | not listed (15% or less) |
| ios-app/text_entry_view.h | 10% (1 of 10) | not listed (15% or less) |
| ios-app/text_entry_view.mm | 7% (7 of 94) | not listed (15% or less) |
| ios-app/vibration.h | 7% (1 of 15) | not listed (15% or less) |
| ios-app/vibration.mm | 6% (8 of 145) | not listed (15% or less) |
| ios-cpu/CMakeLists.txt | 9% (4 of 45) | not listed (15% or less) |
| linux-app/CMakeLists.txt | 21% (4 of 19) | `cmake_minimum_required`, the two C++ standard lines and `find_package(rexglue 0.13.1 ...)`, as in the file `rexglue init` writes |
| linux-app/Dockerfile | 0% (0 of 11) | - |
| linux-app/build.sh | 0% (0 of 12) | - |
| linux-app/codegen.sh | 0% (0 of 8) | - |
| linux-app/input_script.cpp | 9% (16 of 177) | not listed (15% or less) |
| linux-app/main.cpp | 15% (5 of 34) | not listed (15% or less) |
| linux-app/run.sh | 0% (0 of 27) | - |
| linux-app/shot.sh | 0% (0 of 2) | - |
| linux-app/stall_thread.py | 8% (3 of 37) | not listed (15% or less) |
| linux-app/test_stats.cpp | 14% (7 of 49) | not listed (15% or less) |
| tests/pad_input_test.cpp | 4% (5 of 122) | not listed (15% or less) |
| tests/run.sh | 0% (0 of 9) | - |
| tests/text_entry_test.cpp | 6% (5 of 89) | not listed (15% or less) |
| third-party/ReXGlue-LICENSE | 100% (25 of 25) | ReXGlue's licence text, which those repositories carry too |
| third-party/XeniOS-LICENSE | 100% (22 of 22) | XeniOS's licence text, which those repositories carry too |
| tools/check_disc.py | 4% (4 of 111) | not listed (15% or less) |
| tools/check_ios_constants.py | 12% (2 of 16) | not listed (15% or less) |
| tools/disc_check_main.cpp | 38% (3 of 8) | An include line, the `main` line and the loop over the arguments |
| tools/package_ipa.py | 10% (10 of 101) | not listed (15% or less) |

`PROVENANCE.md` itself and the four icon pictures were not counted.

## Every file, by origin

| Files | Origin | Licence |
|---|---|---|
| `ios-app/*` except the icons, `ios-cpu/CMakeLists.txt`, `game_fixes.cpp`, `game_fixes.h`, `viva_manifest.toml`, `disc-manifest.json`, `stage.py`, `build_ipa.sh`, `tools/*`, `tests/*`, `linux-app/*`, `.gitignore`, `README.md`, this file | Written for this port and its sister port; partly rewritten from ibuhs's files, see "What comes from ibuhs" | MIT (`LICENSE`) for our own work; **none** for what is ibuhs's |
| `ios-app/icons/*.png` | Drawn by `ios-app/icon.py`: a striped paper ball on a string. Not taken from the game's art | MIT (`LICENSE`) |
| `third-party/ReXGlue-LICENSE` | The licence text of ReXGlue (Tom Clay; derived from Xenia, Ben Vanik and the Xenia contributors) | BSD-3-Clause; the text itself is reproduced as its licence requires |
| `third-party/XeniOS-LICENSE` | The licence text of XeniOS (the Xenia licence, Ben Vanik) | BSD-3-Clause; as above |

Parts of our code that follow someone else's published interface or pattern:

| Our file | Follows | That project's licence |
|---|---|---|
| `linux-app/CMakeLists.txt`, the `rexglue_*` calls in `ios-cpu/CMakeLists.txt` | The project file that ReXGlue's `rexglue init` writes, and ReXGlue's CMake helpers | BSD-3-Clause |
| `viva_manifest.toml` | ReXGlue's manifest format. The addresses and sizes in it are facts about the game's program file | BSD-3-Clause (the format) |
| `ios-app/remoteio.mm`, `ios-app/controllers.mm` (the driver module), `ios-app/main.mm`, `linux-app/main.cpp`, `game_fixes.cpp` (the `REX_HOOK` macros) | ReXGlue's interfaces for audio drivers, input drivers, modules, the title application and hooks, as declared in its headers | BSD-3-Clause |
| `ios-app/gpu_hold.mm`, `ios-app/overlay_view.mm`, `ios-app/metal_options.h`, `ios-app/metal_driver.h` | Call the Metal driver of the runtime package by exported names only: `RexMetalSetPaused`, `RexMetalSetFillDisplay`, `RexMetalShaderPrebuildProgress`, `RexMetalShaderBacklog`, `RexMetalGpuBusyNanoseconds`, the variable `REX_METAL_OPTIONS`, and the flag `rex_host_gpu_paused` | none (see below); names only, no code |
| `ios-app/main.mm` | Uses the window kind `rex::NativeWindow::Type::kUIKit`, which exists only in the runtime package's version of one ReXGlue header. The header is not in the kit | none for that addition; the name only |
| `tools/check_disc.py`, `ios-app/disc_check.cpp` | The publicly documented layout of Xbox 360 game discs and of the XEX2 file header | facts, no code taken |
| `game_fixes.cpp` | Function addresses in the game's program, found by reading its disassembly as far as each fix needed. No game code is reproduced | - |

## Used by the build, not included

| What | From | Licence |
|---|---|---|
| ReXGlue SDK 0.13.1, `mac-arm64` and `linux-amd64` | ReXGlue's own release, `github.com/rexglue/rexglue-sdk`, checked by sha256 | BSD-3-Clause. Its code generator `rexglue` is GPL-2.0-or-later (it contains the PowerPC disassembler of GNU binutils) and is only run, not linked. The SDK brings SDL3 (zlib) and other libraries with their texts in its `licenses` folder |
| The iOS runtime package `toolchain.tar.gz` | `ibuhs/ac3ios`, commit eca23a965b16f45653880ccbc67d4ef51798c2e0, sha256 aa88899b26a2ab7b4d0903eca7628345b1282acc7dabdb5f81fb36a45a2f8713. Downloaded by `build_ipa.sh` from there to the computer of the person who builds, and checked | Mixed, see below |
| Xcode and the iOS SDK | Apple | Apple's terms |
| CMake, Ninja, Python, Docker with Ubuntu 24.04 packages (clang, Mesa and others, see `linux-app/Dockerfile`) | their projects | BSD-3-Clause, Apache-2.0, PSF, and each package's own |

### The iOS runtime package in detail

| Part | Contents | Licence |
|---|---|---|
| `rexglue-source/out/ios-arm64` | 16 ReXGlue libraries and SDL3, built for iOS | ReXGlue 0.13.1 BSD-3-Clause; SDL3 zlib; inside them FFmpeg and libmspack (LGPL 2.1), MoltenVK (Apache 2.0) and the other libraries named in the package's `licenses`. **Also compiled in: the patches to ReXGlue of `ibuhs/ac3ios` (17 patch files, about 2,900 patch lines), which have no licence.** Their READMEs say the patches "retain" ReXGlue's notice; that is not a licence for the changes. Which patches are in the binaries is inferred, not proven |
| `rexglue-source/include` | 55 ReXGlue headers and `SDL_main.h` | BSD-3-Clause and zlib. `rex/platform/native_window.h` differs from ReXGlue's by 2 lines from one of those patches (the `kUIKit` window kind): no licence for those lines |
| `xenios-gpu/ios/librexgpu-xenos-metal.dylib` | The Metal renderer of XeniOS, built from `github.com/ibuhs/XeniOS` | XeniOS BSD-3-Clause. **Four renderer patches and the glue code around it (a driver file of 852 lines, an overlay, stand-in headers, a host shim) are that author's and have no licence** |
| `licenses` | Licence texts of the libraries | No text covers that author's own parts |

The package cannot be split into a licensed and an unlicensed half: both are in the same binary files. There is no official ReXGlue
build for iOS to use in its place.

What follows from that, and what this kit does about it:

- The kit holds no copy and no mirror of the package, and no header from it. `build_ipa.sh` fetches it from ibuhs's own repository, at
  one fixed commit, and checks it. If ibuhs removes it there, we do not offer it elsewhere.
- We can give nobody any rights to the package. The MIT licence of this kit covers our own work in the kit only.
- An app built with it contains those libraries (in its `Frameworks` folder) and their licence texts (in `Licenses`), together with
  the game's translated program. It is for the person who built it and must not be passed on.
- Someone who wants no unlicensed part has to build ReXGlue 0.13.1 and upstream XeniOS for iOS from the official sources with
  changes of their own. The kit does not provide that. `README.md` lists what the app expects from such a build.

## The game

*Viva Piñata* is by Rare and was published by Microsoft Game Studios. The kit works with one edition of the Xbox 360 disc
(`disc-manifest.json`: title ID, media ID, version, and the sha256 of its program file `default.xex`; these identify the disc and
contain nothing of it). The disc image, the program file, the code translated from it (`local/generated`) and the app are made and
kept on the computers of the person who owns the disc. `.gitignore` keeps them out of the repository.
