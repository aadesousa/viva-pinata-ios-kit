# Viva Piñata on iPhone: build kit

Builds an iPhone app from **your own Xbox 360 disc** of *Viva Piñata* (2006). The game's program is translated to C++ on your computer with
[ReXGlue](https://github.com/rexglue/rexglue-sdk) and compiled for the phone; the game's files stay in your disc image, which you copy
to the phone yourself.

- **Unofficial.** Not connected with, or approved by, Rare, Microsoft, Xbox Game Studios or Apple.
- **No game files and no game code are in this repository, and no app is distributed.** You need your own disc, an image of it, and you
  build the app yourself.
- **The app you build contains the game's translated program. Do not share it**, nor the `local` folder the build makes.
- **A game controller is required.** There are no touch controls.
- **It runs on a real iPhone.** The owner of this repository installed a build made from the same port code and confirmed that it
  works. How far the game was played there was not written down, and most of the game is untested everywhere. See
  [What works, and what is untested](#what-works-and-what-is-untested).
- **It owes a lot to [ibuhs](https://github.com/ibuhs).** The build uses ibuhs's iOS runtime, and some files here were rewritten from
  ibuhs's iPhone ports. That work has no licence and we have no permission for it. Read [Credit to ibuhs](#credit-to-ibuhs-and-what-has-no-licence).

The steps, in short: check your disc image (step 2), translate the game's program (step 3), let a Mac make the app (step 4), install it,
copy the disc image to the phone and play (step 5).

## What you need

| | Exact version | Notes |
|---|---|---|
| Viva Piñata, Xbox 360 disc | the edition with media ID `690B3287` (title ID `4D5307F2`, version 0.0.0.1) | checked by the kit and again by the app; other editions are refused |
| An image of that disc | one `.iso` file, about 7.8 GB | made from your own disc; how depends on your equipment and is not covered here |
| iPhone | iOS 26 or newer | needs 8 GB free for the image. Only one phone has been tried, with iOS 27 |
| Game controller | Bluetooth or USB-C: Xbox, PlayStation, Backbone or another MFi controller | required. Only a Backbone One has been tried |
| A way to install the app | a sideloading program (SideStore, AltStore, Sideloadly) that signs the unsigned IPA with your Apple ID | |
| Mac with Xcode | Xcode 26.6 was used | plus CMake 3.25 or newer and Ninja (`brew install cmake ninja`), and Python 3 |
| ReXGlue SDK | **0.13.1** exactly | fetched and checked by the build script (Mac) or by you (Linux, step 3) |
| The iOS runtime package by ibuhs | one exact file, see below | fetched and checked by the build script, from ibuhs's own repository |
| Linux with Docker | only for step 3 B | Ubuntu 24.04 in the container; any x86-64 Linux as host |
| Free disk space | 1 GB on the Mac; 3 GB on Linux (2 GB of it the container image) | besides Xcode and the disc image |

## Credit to ibuhs, and what has no licence

[ibuhs](https://github.com/ibuhs) brought other Xbox 360 games to the iPhone with ReXGlue before this port existed:
[BatmanACiOS](https://github.com/ibuhs/BatmanACiOS), [SpecOpsiOS](https://github.com/ibuhs/SpecOpsiOS) and
[ac3ios](https://github.com/ibuhs/ac3ios). This port would not exist without that work. Two things here depend on it:

- **The iOS runtime** that the build downloads is ibuhs's (next section).
- **Some files in this kit were rewritten from ibuhs's files, and several still resemble them** in structure, order or wording:
  mainly `ios-app/main.mm`, `ios-app/overlay_view.mm`, `ios-app/gpu_hold.mm`, `ios-app/remoteio.mm`, `ios-app/cpu_log.h`,
  `ios-app/metal_options.h`, `ios-app/Info.plist.in`, the two iOS `CMakeLists.txt`, parts of `game_fixes.cpp`, and
  `linux-app/input_script.cpp`. The full list is in [PROVENANCE.md](PROVENANCE.md).

Those three repositories have **no licence**. ibuhs was [asked for one](https://github.com/ibuhs/BatmanACiOS/issues/1) on 2026-12-25 and
had not answered by 2026-12-29. **So this part has no licence from ibuhs, and nobody gave us permission.** We cannot pass on any
rights to it, and our MIT licence does not cover it.

**ibuhs: if you want any of this removed, open an issue here or answer there, and it will be taken down.**

## The iOS runtime

ReXGlue publishes its SDK for Windows, Linux and the Mac. There is no official build of its runtime for iOS, and it has no Metal
graphics driver. The app needs both. The only iOS build of the ReXGlue 0.13.1 runtime known to us is ibuhs's file `toolchain.tar.gz`:

    https://raw.githubusercontent.com/ibuhs/ac3ios/eca23a965b16f45653880ccbc67d4ef51798c2e0/toolchain.tar.gz
    sha256 aa88899b26a2ab7b4d0903eca7628345b1282acc7dabdb5f81fb36a45a2f8713   (9,884,544 bytes)

It holds ReXGlue's libraries and SDL3 built for iOS, ReXGlue's headers, and the Metal renderer of
[XeniOS](https://github.com/xenios-jp/XeniOS). Those are open source, and their licence texts are in the package. In the same binary
files are ibuhs's own patches and glue code, **which have no licence**. [PROVENANCE.md](PROVENANCE.md) has the details.

- **This kit contains none of it** and we do not host a copy. `build_ipa.sh` downloads it from ibuhs's repository to your Mac and stops
  if the checksum differs. If ibuhs removes the file, the kit can no longer be built without a copy of your own.
- **We cannot give you any rights to it.** Whether to use it is your decision.
- **An app built with it contains those libraries and must not be passed on.** (It must not anyway: it contains the game's program.)
- To use no unlicensed runtime you would have to build ReXGlue 0.13.1 and XeniOS for iOS yourself. We have not done that. What the app
  expects from such a build is listed under [For developers](#for-developers).

The ReXGlue SDK for the Mac and for Linux is another matter: it is the official release, under ReXGlue's licence, downloaded from
ReXGlue with a checksum.

## Step 1: get the kit

Download this kit (green *Code* button, or `git clone`) to the Mac, and to the Linux computer if you use step 3 B. Everything below is
typed in the kit's folder.

## Step 2: check your disc image

```bash
python3 tools/check_disc.py /path/to/VivaPinata.iso
```

It must print a line that starts with `PASS`. The image is only read, never changed. `FAIL` with a reason means the image is incomplete
or is another game or another edition; the kit's fixes are made for one program file and will not work with another.

## Step 3: translate the game's program

This turns `default.xex` from your image into about 100 MB of C++ in `local/generated`. It is your copy of the game in another form:
it stays on your computers, and `local` is ignored by git.

**A. On an Apple Silicon Mac.** Nothing to do here: step 4 does it when you give it the image. *This way has not been tried* (our Mac
is an Intel one, and the SDK's code generator for the Mac is for Apple Silicon only).

**B. On Linux, with Docker.** This is the way that was used and tested. It took 7 seconds.

```bash
docker build -t viva-linux linux-app

mkdir -p local
curl -fL -o local/rexglue-linux.zip https://github.com/rexglue/rexglue-sdk/releases/download/v0.13.1/rexglue-sdk-0.13.1-linux-amd64.zip
echo "ea928eeeda906e8e1b6d0bc3d67c0a8969e1c35be42a349e3a2f94cdf003162c  local/rexglue-linux.zip" | sha256sum -c
unzip -q local/rexglue-linux.zip -d local/sdk-linux

python3 stage.py /path/to/VivaPinata.iso
linux-app/codegen.sh
```

Then copy the folder `local/generated` into `local/` of the kit on the Mac, so that there is `local/generated/default/sources.cmake`.

## Step 4: the Mac makes the app

Read [The iOS runtime](#the-ios-runtime) first: the script downloads that package from ibuhs's repository. Then:

```bash
./build_ipa.sh                              # after step 3 B
./build_ipa.sh /path/to/VivaPinata.iso      # step 3 A: translate here first
```

The script fetches the ReXGlue SDK for the Mac from ReXGlue's release and the iOS runtime package from ibuhs's repository, checks both
against their sha256, compiles, and checks and packs the app. The result is `out/VivaPinata-unsigned.ipa`, about 19 MB. Our build took 2 minutes with 3 compiler jobs on a fast desktop computer; allow more
on a laptop. If something fails, fix it and run the same command again: finished parts are kept.

Settings, if you need them: `VIVA_JOBS=8` (compiler jobs, default 4), `VIVA_BUNDLE_ID=com.yourname.vivapinata` (the default is
`io.github.aadesousa.vivapinata`; sideloading programs usually change it, and if you sign the app yourself, use one of your own),
`VIVA_RUNTIME=/path/to/toolchain.tar.gz` (use a copy you already have; nothing is downloaded then).

## Step 5: install, copy the disc image, play

1. Give the IPA to your sideloading program, which signs it with your Apple ID and installs it. With a free Apple ID the app stops after
   7 days and has to be signed again; saves stay if you install over the old app.
2. Start the app once. It says that the disc image is missing.
3. Copy your `.iso` into the app's folder: in the Files app under *On My iPhone > Viva Pinata*, or from a computer with file sharing.
   Then choose *Check again*. The app checks the image the same way as step 2.
4. Connect a controller and choose *Play*.

The controls are the game's own, as on the Xbox 360. What the app adds:

| | |
|---|---|
| Hold View and Menu for a second (or tap the screen twice) | the app's settings |
| Vibration | the phone vibrates in place of the controller; on, off and a test in the settings |
| Skip intro videos | on at first: the logos and the opening film are left out. The garden's story films still play |
| Picture | original shape or fill the screen |
| Naming a piñata or a garden | a key grid worked with the controller replaces the Xbox keyboard |
| Direction pad | also steers the game's flower menus, which on the console take the left stick only |

## Where the files are on the phone

Everything is in the app's own folder, which the Files app shows under *On My iPhone > Viva Pinata*:

| File | What it is |
|---|---|
| your `.iso` | the disc image; it may be in a folder up to two levels down |
| folders made by the runtime | the game's saves (gardens, profile) and the runtime's settings |
| `viva-pinata.log` | a readable log; `viva-pinata.old.log` is the run before |

Deleting the app deletes all of them, the image and the saves included.

## What works, and what is untested

**On an iPhone** (one phone: an iPhone with the A19 Pro chip, iOS 27 and a Backbone One controller): the owner of this repository
installed build 4 and reported that it works. That build was made from the same port code as this kit, with another bundle identifier.
No list was kept of what was tried, so these have no report of their own from a phone: long sessions, heat and memory use, vibration,
the text entry on screen, each settings row, and saving. Please report what you find.

**The app made by this kit** builds, links and passes the packaging checks (arm64, iOS 26, all libraries present, no game data
inside). That was checked with an earlier copy of this kit. Since then only the texts, the default bundle identifier and the download step
of `build_ipa.sh` have changed. This exact version has not been built on a Mac, and no app built from the kit itself has been on a phone.

Tested on Linux (the same translated program and the same game-specific fixes, with ReXGlue's Vulkan renderer, played by a scripted
controller and looked at in screenshots):

- start to the title screen, profile, main menu, a new garden, the first part of the tutorial (digging, the first Whirlm, grass seed,
  the Whirlm house); autosave, *Save and Quit*, and loading the garden again
- 30 minutes in the garden: 30 frames a second on average (the game's own limit), no late sound counted
- ten starts in a row: all reached the saved garden
- the intro switch; the direction pad in the flower menus; renaming a piñata through the keyboard hook; vibration requests when
  digging; unplugging and plugging the controller
- the kit itself, from a fresh copy: step 2, `stage.py` and `linux-app/codegen.sh` of step 3 B, and `build_ipa.sh` of step 4 on an
  Intel Mac, which gave a complete IPA. The translated code was the same, function for function, as the one played on Linux. Not
  run again for this: `docker build` (the container image already existed, made from the same `Dockerfile`) and the download of the
  Linux SDK

Not tested anywhere:

- the tutorial from the romance lesson on, the shop, planting anything but grass seed, naming a garden, most of the game after the
  first half hour
- sound was recorded and measured, but nobody listened to it
- step 3 A (translating on a Mac), other Xcode versions, other iPhones and controllers, iPads. The app does not install below iOS 26

## Known problems

- No fault has been reported from the phone so far. With one phone and one player that says little.
- There is no Xbox Live: expect the game's online functions not to work. Not tried.
- The game runs at 30 frames a second. That is its own limit.
- With the *New shaders* setting on *Wait for them* (the default), the picture can pause briefly the first time something new is
  drawn. *Build while playing* avoids the pause but things can flash black or in wrong colours for a moment.
- With a free Apple ID the app stops after 7 days and has to be signed again.

## Reporting a problem

Open an issue in this repository. Say which step failed and the exact message, or for a problem in the game: your iPhone model, iOS
version and controller, where in the game it happened, and attach `viva-pinata.log` from the app's folder.
**Never post game files, the disc image, the `local` folder or the app, and do not ask for them.**

## Common errors

| You see | What to do |
|---|---|
| `FAIL not the disc of Viva Pinata: media_id is ...` | Another edition of the game. The kit works with media ID 690B3287 only. |
| `FAIL ... lies beyond the end of the image` | The image is not complete. Copy it again. |
| `FAIL no Xbox 360 game partition found` | Not a plain disc image. Packed or converted formats do not work. |
| `the iOS runtime package could not be fetched` | No connection, or its author has removed the file. We do not have a copy to give; see [The iOS runtime](#the-ios-runtime). |
| `is not the expected file` | A download is damaged or is another version. Delete it and fetch it again. |
| `the SDK's code generator runs on Apple Silicon only` | Use step 3 B. |
| `'ninja' is missing` | `brew install cmake ninja` |
| `package_ipa: ... must not be in the app` | Game data got into the bundle. Delete `build` and run the script again. |
| The app says the image is another edition, or not complete | Same as step 2; wait until the copy to the phone has finished. |
| The app shows *The game stopped* | Report it with `viva-pinata.log`. |

## For developers

- `viva_manifest.toml`: what the code generator is told about this program. `game_fixes.cpp`: the game-specific code (two busy waits
  that now pause, the intro switch, the keyboard hook, the direction pad in flower menus). The addresses belong to the one
  `default.xex` named in `disc-manifest.json`.
- `ios-app`: the app (start screen, settings and text entry over the game, controller, vibration, sound driver, pause in the
  background). `ios-cpu`: compiles the translated program. `tools/package_ipa.py`: checks and packs the bundle.
- `linux-app`: a test build for Linux. After step 3 B: `linux-app/build.sh 4`, then `linux-app/run.sh /path/to/VivaPinata.iso` starts
  it in a container on a virtual display (it expects a GPU at `/dev/dri/renderD128`); `run.sh` and `input_script.cpp` describe the
  scripted controller, and `linux-app/shot.sh name` saves a screenshot.
- `tests/run.sh <SDK include folder>`: the controller test and the text entry test, on any computer (`CXX=g++` works).
- What the app expects from an iOS runtime, if you build your own: the ReXGlue 0.13.1 libraries as `.dylib` files built with
  `REX_PHYSICAL_OFFSET_IN_CODE=1` (`librexbase`, `librexppc`, `librexapp`, `librexkernel`, `librexxam`, `librexxbdm`,
  `librexfilesystem`, `librexhid`, `librexapu`, `librexui`, `librexgpu`, `librexapu-sdl3`, `librexhid-sdl3`, `librexui-sdl3`,
  `librexgpu-xenos-vulkan`) and `libSDL3.0.dylib`; headers in which `rex::NativeWindow::Type` has a member `kUIKit` whose window is a
  `UIWindow*`; and a graphics driver `librexgpu-xenos-metal.dylib` that the runtime loads for `--gpu.driver=metal`. Without that file
  the app falls back to `--gpu.driver=vulkan`. The driver's optional functions are looked up by name in `ios-app/gpu_hold.mm`,
  `ios-app/overlay_view.mm` and `ios-app/metal_options.h`; `ios-app/CMakeLists.txt` and `tools/package_ipa.py` list the files.

## Licence and credits

MIT for **our own work** in this repository, see [LICENSE](LICENSE). Not covered: anything in our files that is ibuhs's (see
[Credit to ibuhs](#credit-to-ibuhs-and-what-has-no-licence)), the licence texts of others in `third-party`, the game, and everything the
build downloads. Where every part comes from is in [PROVENANCE.md](PROVENANCE.md).

- [ibuhs](https://github.com/ibuhs): the iOS runtime package, and the iPhone ports this one learned from

- [ReXGlue](https://github.com/rexglue/rexglue-sdk) 0.13.1 translates the game's program and is the runtime it runs on. ReXGlue is
  derived from [Xenia](https://xenia.jp)
- [XeniOS](https://github.com/xenios-jp/XeniOS) is where the Metal renderer comes from
- [SDL](https://libsdl.org) 3
- *Viva Piñata* is by Rare, published by Microsoft Game Studios
