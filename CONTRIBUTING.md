# Contributing to Leonida First Responder

Bug reports, callout ideas and code are all welcome.

- [Issues](https://github.com/realxero/Leonida-First-Responder/issues) to report a bug you can reproduce or to propose a specific improvement.
- [Releases](https://github.com/realxero/Leonida-First-Responder/releases/latest) for the latest version.

## Reporting a problem

Include the mod and VISE versions, your runner, your duty type, the controls you used and the steps to reproduce it. The launcher can open `vise.log`; paste the relevant lines. Remove personal information and private paths first.

## Contributing code

1. Fork the repository and make a branch.
2. Describe the change and the expected behavior in your pull request.
3. Run the checks (below). If you have the game, also check that the mod loads and test what you changed with keyboard and controller.

Scripts are written in Luau; the plugins are C++ and Rust. Keep command identifiers, the `{1}`-style placeholders in translations, and the licenses of components taken from earlier projects.

Many identifiers, comments and translation keys are in French: the code base comes from Leonida Dispatch, whose catalogs use the French text as the key. Translations live in [locales/](locales) (`locales/en.json` holds the English text) and are compiled into `scripts/lib/leonida_responder/langues/lang_*.luau` with `python tools/build-locales.py`.

## Where things are

| Path | What it holds |
| --- | --- |
| [scripts/leonida_responder.luau](scripts/leonida_responder.luau) | Entry script loaded by VISE. VISE refuses scripts over 262,144 bytes, so new systems go in their own module |
| [scripts/lib/leonida_responder/](scripts/lib/leonida_responder) | Luau modules by theme: missions, backup, garage, radio and more |
| [scripts/leonida_responder/voice/](scripts/leonida_responder/voice) | Radio voice lines (Opus) |
| [plugins-source/leonida_fr_swat/](plugins-source/leonida_fr_swat) | `leonida_fr_swat.asi` (C++): SWAT weapons and outfit reading |
| [plugins-source/leonida_rs/](plugins-source/leonida_rs) | `leonida_rs.asi` (Rust): backup, locker room, traffic, partner, teleport and radio voices |
| [plugins-source/leonida_ui/](plugins-source/leonida_ui) | `leonida_ui.asi` (Rust): on-screen display |
| [tests/](tests) | Offline tests, run against VISE's fake game |
| [tools/](tools) | Checks, plugin builds, translations and voices |
| [installer/](installer) | Windows launcher and its build script |

[GUIDE-DU-MOD.md](GUIDE-DU-MOD.md) maps every folder and module (in French for now).

`leonida_native.asi` 0.4.23 comes from Leonida Patrol and is shipped as a binary. Only its save file path was changed, with [tools/patch-save-path.py](tools/patch-save-path.py). `plugins-source/leonida_fr_swat/` holds an older version of its source: do not rebuild `leonida_native.asi` from it.

## Checks and tests

Every push runs the [Build workflow](.github/workflows/build.yml): offline checks and the Luau tests on Linux, and the plugins and launcher on Windows. Tagging a version (`v0.2.0`) also publishes a release.

On Linux or macOS, with a checkout of [VISE](https://github.com/letilav0/VISE) at tag `v0.9.0`:

```sh
tools/check.sh ../VISE
```

This checks the translation catalogs, runs VISE's script validator, looks for undeclared names, and checks script sizes, `mods.json` and the plugins' save path. The Luau tests run with `vise-mod-test`, built from the same VISE checkout:

```sh
cmake -S ../VISE -B ../vise-build -DCMAKE_BUILD_TYPE=Release -DVISE_BUILD_LUAU_PLUGIN=ON
cmake --build ../vise-build --target vise_mod_test
../vise-build/hosts/mod-test/vise-mod-test scripts --tests tests --lib ../VISE/scripts/lib --natives ../VISE/profiles/natives.1.0.2.1.json
```

On Windows, `.\tools\verifier.ps1 -Sdk <VISE SDK folder> -Vise <VISE install folder>` runs the same checks and tests.

## Building on Windows

Plugins build into `build\plugins` with Visual Studio Build Tools (C++) and Rust; `-Installer` also copies them into `plugins\`:

```powershell
.\tools\build-plugins.ps1 -Sdk <VISE folder>\sdk
```

To build the launcher, put the VISE Runner Bundle zip at `installer\vise-bundle.zip` and run this from the repository root in Windows PowerShell. It produces `LeonidaFirstResponderLauncher.exe`:

```powershell
.\installer\build-installer.ps1
```

The code is under the [GPL-3.0](LICENSE).
