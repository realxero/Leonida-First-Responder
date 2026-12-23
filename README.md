# Leonida First Responder

<p align="center">
  <img src=".github/banner.jpg" alt="Leonida First Responder banner" width="100%">
</p>

**Leonida First Responder** is a free police mod for **GTA VI on PC**, in the spirit of LSPDFR. Go on duty, gear up at the station, patrol Leonida, answer dispatch calls, run traffic stops and pursuits, call for backup, and work your way up the ranks. You can also join a NOOSE SWAT unit for the most dangerous calls.

The mod is in **English by default**, with Spanish, French and Simplified Chinese also available. Dispatch, your officer and other units have pre-recorded radio voices in each language.

[![Build](https://github.com/realxero/Leonida-First-Responder/actions/workflows/build.yml/badge.svg)](https://github.com/realxero/Leonida-First-Responder/actions/workflows/build.yml)

### [⬇ Download the latest release](https://github.com/realxero/Leonida-First-Responder/releases/latest)

> Leonida First Responder is a fork of [Leonida Dispatch](https://github.com/Fritix8477/leonida-dispatch) by Fritix, which grew out of Leonida Patrol by Zockernext. See [Credits](#credits).

## Features

### Interactive police radio

Open the radio with **F6** on keyboard or **LB + D-pad Down** on a controller. Dispatch, citizen interactions, backup, duty, vehicle controls and settings are all in one place.

- Accept or decline calls, pick a mission that fits your duty type, and send radio codes.
- Set your unit busy or available, and read back recent dispatch traffic.
- See the stop menu right on the radio during a call. The report and documents stay on screen while you choose your next action.
- Request a police unit, an ambulance, a tow truck or a prisoner transport.
- Rebind keys in game, with QWERTY and AZERTY presets.

### Patrol and career

- Go on duty at the station as a regular patrol officer or as SWAT.
- Patrol freely, respond to dispatch, or act on your own initiative.
- Earn experience, rank up, and manage your budget to buy equipment.
- Follow the rules of duty and match your use of force to the situation.

### Callouts

Dispatch sends calls throughout your shift, from everyday incidents to high-risk operations.

- Shoplifting, purse snatching and traffic collisions.
- Suspects fleeing on foot or in vehicles.
- Armed individuals, gang shootouts and ambushes.
- Armed alarms at stores, gas stations and banks.
- Shootouts with several suspects, waves of hostile reinforcements, and securing the scene.

You can also pick a call directly from **Radio → Dispatch & callouts → Choose a callout**.

### Traffic stops and arrests

- Pull vehicles over to the side of the road.
- Ask for the driver's papers and check the license and plate.
- Run a breathalyzer and decide what happens next.
- Write a ticket, cuff or arrest suspects depending on the situation.
- Drive prisoners to the station or request a transport.

### SWAT / NOOSE duty

Choose **SWAT patrol** when you go on duty to get only high-risk calls.

- Two NOOSE tactical outfits, heavy and light.
- Tactical kit with a **Duke 556** carbine, attachments and a service pistol.
- **Brute Police Riot**, **Hauners Brigade Police** and **Hauners APC Police** armored vehicles, with livery choice.
- Armed calls, perimeter control and weapon seizures.

### Garage, armory and locker room

- 17 police vehicle models in categories, with livery selection.
- Preview a vehicle before you buy, equip or take it out.
- Interactive armory to buy weapons, change attachments and choose your service loadout.
- Locker room for your uniform, armor, medical supplies and ammo.

### Backup and emergency services

Request police patrols, pursuit backup, prisoner transport, an ambulance or a tow truck during a call.

In a pursuit, request a spike-strip roadblock or a helicopter from **Backup and emergency services**. You can also lay a spike strip by hand on foot, then clear the roadblock from the radio. Roadblocks and air support are still experimental.

## Requirements

- Windows, GTA VI build `1.0.2.1`, and a runner such as LARP / Larp More Better.
- [VISE](https://github.com/letilav0/VISE) 0.8.0 or newer. The launcher sets VISE up for you if needed.

## Installation

### With the launcher (recommended)

1. Download `LeonidaFirstResponderLauncher.exe` from the [latest release](https://github.com/realxero/Leonida-First-Responder/releases/latest) and close the game.
2. Open the launcher and select your game or runner folder.
3. Click **Install mod**, then **Launch game**.

The launcher also lets you change settings and key bindings, and checks for updates.

If you had **Leonida Dispatch** or **Leonida Patrol** installed, the launcher removes it (both would run at once) and moves your career save over to `scripts/.data/leonida_responder.json`. A copy of the old save is kept next to it as `leonida_responder.json.before-rename`.

### Manual install

1. Install VISE for your runner with `Install-VISE.cmd` from the [VISE Runner Bundle](https://github.com/letilav0/VISE/releases).
2. Remove any older version: `scripts/leonida_dispatch.luau`, `scripts/leonida_dispatch/`, `scripts/lib/leonida_dispatch/`, `scripts/leonida_patrol.luau`, `scripts/leonida_patrol/` and `scripts/lib/leonida_patrol_*.luau`. To keep your career, rename `scripts/.data/leonida_dispatch.json` (or `leonida_patrol.json`) to `leonida_responder.json`.
3. Download `LeonidaFirstResponder.zip` from the [latest release](https://github.com/realxero/Leonida-First-Responder/releases/latest). Copy its `scripts` folder into VISE's `scripts` folder, and the four `.asi` files from its `plugins` folder into VISE's `plugins` folder.
4. In the `[vise]` section of `vise.ini`, set `enable_overlay = true`, `max_source_bytes = 262144` or more, and `tick_hz = 144` or more.
5. Start the game. The line `leonida_responder: loaded` in `vise.log` confirms the mod loaded.

## Getting started in game

1. Go to the **Key Lento** police station, open the radio and choose **Duty and equipment → Go on duty**.
2. Pick your patrol type, uniform, weapons and vehicle.
3. Patrol Leonida and accept a call from dispatch.
4. Follow the map marker, handle the call, and request backup if you need it.
5. Finish the call to progress your career.

You can move your stations and garages from **F4 → Extensions & Custom Menus → Leonida First Responder: Places**, for example to set up your station in Vice City.

## Controls

Everything is on the radio. Open it with **F6** or **LB + D-pad Down**, move with the arrow keys or D-pad, confirm with Enter / **A**, and go back with Backspace / **B**.

These shortcuts are also available for direct access:

| Action | Controller | Keyboard |
| --- | --- | --- |
| Open the radio | LB + D-pad Down | F6 |
| Go on or off duty | Radio → Duty | Alt + P |
| Accept a call | D-pad Right or LB + D-pad Right | Alt + Y |
| Decline a call | LB + D-pad Left (call waiting) | Alt + N |
| Pull a vehicle over / interact | D-pad Left or LB + D-pad Up | Alt + R |
| Talk to a nearby person | Y (on foot) | Alt + R |
| Request backup | Radio → Backup | Alt + B |
| Leave a call | LB + D-pad Left (no call waiting) | Alt + X |
| Request prisoner transport | RB + D-pad Right | Alt + T |
| Emergency lights | RB + D-pad Up or L3 | Q (QWERTY) / A (AZERTY) |
| Siren | RB + D-pad Down | G |
| Give an order while aiming | X | Alt + G |

In menus on a controller, use the D-pad, **A** to confirm and **B** to go back. In the garage, use **LB/RB** or left/right to change category, **X** to choose the livery and **A** to show the selected vehicle.

Change keys in **Radio → Settings → Keyboard shortcuts**, or in the launcher.

## Languages

English is the default. Spanish, French and Simplified Chinese are also available: change the language in **Radio → Settings → Language**, the F4 menu, or the launcher. Menus, messages and radio voices follow the language you choose. All voice lines are pre-recorded; no speech synthesis or internet connection is needed while playing.

To add a language, see the [translation catalogs](locales/README.md).

## Callout packs

Anyone can add calls, agencies and stations with a callout pack: one `.luau` script placed next to `leonida_responder.luau` that talks to the mod through its public API. The mod ships with an example pack (`leonida_responder_pack_example.luau`) that adds three calls. See the [callout API guide](CALLOUT-API.md).

## Help and bug reports

- [Releases](https://github.com/realxero/Leonida-First-Responder/releases)
- [Report a problem](https://github.com/realxero/Leonida-First-Responder/issues/new/choose)
- [Contributing](CONTRIBUTING.md)

When reporting a problem, include your runner, the mod and VISE versions, and `vise.log`. If the game hangs, also attach LARP's full `play.log` and say whether it also hangs when you start the runner without the mod. The warning `host DLL: outside the host policy, refused dll="rpcrt4.dll"` comes from LARP's HLE layer and also shows up in working sessions; none of this mod's plugins import that DLL.

## Credits

Leonida First Responder stands on the work of others:

- **Fritix** — [Leonida Dispatch](https://github.com/Fritix8477/leonida-dispatch), the project this mod is forked from (v1.1.12-fr.3.38): the radio, career, SWAT duty, garage, backup, roadblocks, multilingual voices, launcher and plugins. See Fritix's [credits page](https://fritix8477.github.io/leonida-dispatch/credits/) for everyone who helped build it.
- **Zockernext and contributors** — Leonida Patrol, the original GTA VI police mod that Leonida Dispatch grew from, and `leonida_native.asi`.
- **ItsMK1 and contributors** — Florinida FR, whose interactive radio, roadblock and spike-strip ideas and roadblock model identifiers informed Leonida Dispatch.
- **letilav0** — [VISE](https://github.com/letilav0/VISE), the mod loader and scripting framework this mod runs on.
- **ACDevkit and the Kerosene contributors** — the inventory and weapon catalog.
- Voice models and datasets for the radio recordings, listed in the [third-party notices](scripts/leonida_responder/third_party_notices.txt).

LSPDFR by G17 Media was the inspiration for the feature set. No LSPDFR code or assets are used.

## License

[GPL-3.0](LICENSE), like Leonida Dispatch and Leonida Patrol. Third-party components and their licenses are listed in the [third-party notices](scripts/leonida_responder/third_party_notices.txt). The history of the project before the fork is in [CHANGELOG.md](CHANGELOG.md) (in French).
