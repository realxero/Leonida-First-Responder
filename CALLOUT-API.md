# Leonida First Responder callout API (version 1)

Add your own calls, agencies and stations to Leonida First Responder without touching its files. A **callout pack** is one `.luau` script placed in the game's `scripts` folder next to `leonida_responder.luau`. It talks to the mod through VISE's cross-script calls (`vise.exports`) and listens to what happens on duty (`vise.events`). Both need VISE 0.9.0 or newer.

The quickest start is to copy [`scripts/leonida_responder_pack_example.luau`](scripts/leonida_responder_pack_example.luau). It adds three working calls: a package theft, a bail jumper and a loud party.

## How a pack connects

1. Pick a pack name: up to 32 letters, digits, `_` or `-`. Your calls get ids like `mypack:porch_pirate`.
2. On a tick, once `vise.exports.has("leonida_responder.register_callouts")` is true, call `register_callouts` with your list.
3. Listen for `leonida_responder:ready`. The mod sends it each time it loads, and a reload starts it fresh, so register again when you hear it.

Registering again with the same pack name replaces that pack's calls, so registering twice is harmless.

```luau
local PACK = "mypack"
local CALLS = { --[[ your calls, see below ]] }
local registered = false

vise.events.on("leonida_responder:ready", function() registered = false end)

vise.on_tick(function()
    if registered or not vise.exports.has("leonida_responder.register_callouts") then return end
    local ok, added, errors = pcall(vise.exports.call, "leonida_responder.register_callouts", PACK, CALLS)
    if ok then
        registered = true
        vise.log(PACK .. ": " .. added .. " call(s) added")
        for _, e in errors do vise.log(PACK .. ": " .. e) end
    end
end)
```

Every call the mod refuses comes back in `errors` with the reason, and is written to `vise.log` too.

## Writing a call

A call is a plain table, the same fields the built-in calls use (`scripts/lib/leonida_responder/missions/calls.luau`). Only `id`, `title` and `brief` are required.

Any text can be a string or one text per language: `{ en = "...", fr = "...", es = "...", ["zh-CN"] = "..." }`. The player's language is used, English when that one is missing.

| Field | Value | What it does |
|---|---|---|
| `id` | 1-40 letters, digits, `_` | Unique within your pack |
| `title` | text, up to 80 bytes | The call's name in the offer, the radio list and hints |
| `brief` | text, up to 240 bytes | What dispatch says when offering it |
| `more` | list of up to 4 texts | Other ways dispatch can say it |
| `voice` | a built-in clip name, e.g. `shoplift`, `drunk`, `fugitive`, `disturbance_2` | The dispatch voice line played with the offer; without it the offer is text only |
| `weight` | 0-10, default 1 | How often it comes up compared to other calls |
| `day`, `night` | 0-10 | Weight factor by the game clock (night is 21:00-5:00) |
| `flee` | 0-1 | Chance the suspect does not simply comply |
| `moods` | `{ flee_early, flee_late, stall }`, each 0-1, sum at most 1 | Exact chances instead of `flee`; the rest comply |
| `warrant`, `contraband` | 0-1 | Chances in the suspect's record |
| `stolen`, `dui` | true/false | The car is stolen; the driver is drunk |
| `start_pursuit` | true/false | The chase starts as soon as the suspect is found |
| `record` | table | Fixed record fields: `license` (`Valid`, `Suspended`, `Expired`, `None`), `registration` (`Valid`, `Expired`), `insurance` (`Valid`, `None`), `warrant`, `stolen`, `dui`, `drugs`, `crime_arrest` (true/false), `bac` (number) |
| `far` | true/false | `false` keeps the call near the player; otherwise it can be 300 m to 1.5 km away |
| `places` | list of `gas`, `shop`, `bank`, `bar`, `auto`, `gym` | Kinds of place the call happens at |
| `require_place` | true/false | Only offer the call when a matching place is found (needs `places`) |
| `high_risk` | true/false | Reported armed threat: also offered on SWAT duty |
| `twists` | up to 3 of `{ text, chance, after, record, mood }` | Dispatch passes on a new report while you look for the suspect: `chance` 0-1, `after` seconds (default 20), `record` changes as above, `mood` one of `comply`, `flee_early`, `flee_late`, `stall` |

Calls on foot (the suspect is a pedestrian you walk up to):

| Field | Value | What it does |
|---|---|---|
| `on_foot` | true | The suspect is on foot |
| `crime` | `theft`, `drunk`, `disturbance`, `suspicious` | What they did; decides their answers and the citations |
| `drunk` | true/false | The person has been drinking |
| `arrest_chance` | 0-1 | Chance the crime alone justifies an arrest |
| `carry_item` | `{ text, arrest, theft, chance }` | What a frisk finds; `arrest` makes it an arrestable offence |
| `other_party` | true/false | A second person nearby gives a statement when you walk up |
| `fight` | true/false | The two fight until you arrive (implies `other_party`) |
| `party_title` | text, up to 40 bytes | Title of their statement, e.g. `VICTIM` |
| `party_says` | `{ guilty = { texts }, clean = { texts } }` | What they say, by whether the suspect can be arrested |

Limits: 50 calls per pack, 200 from all packs together. Scenes (staged crashes) and shootouts are built-in only for now.

## Exports

All names start with `leonida_responder.` and are called with `vise.exports.call(name, ...)`. Wrap the calls in `pcall`: the mod may not be installed or may still be loading.

| Export | Returns | What it does |
|---|---|---|
| `api_version()` | `1` | The API version |
| `register_callouts(pack, calls)` | added, errors | Adds or replaces your pack's calls |
| `unregister_callouts(pack)` | removed | Takes your pack's calls away |
| `list_callouts(pack?)` | list of ids | All calls, or one pack's |
| `register_agencies(pack, list)` | added, errors | Adds agencies: `{ id, name, short, kind = "police" or "sheriff", uniforms = { locker uniform names } }` |
| `register_stations(pack, list)` | added, errors | Adds stations to the map: `{ id, x, y, z, name?, kind?, agency? }`, up to 10 per pack. `agency` is a built-in id or one of yours |
| `offer_callout(id)` | ok, why | Dispatch gives the player that call now, as the radio's mission list does. The player must be on duty and free |
| `status()` | table | `{ on_duty, mode, busy, call, prisoners, xp, rank, agency = { id, name, short } }` |
| `notify(title, body, seconds?)` | ok | Shows a message the way dispatch does (2-15 seconds) |

The built-in agencies and stations are in `scripts/lib/leonida_responder/data/agencies.luau`: `klpd`, `hpd`, `wbpd`, `vcpd`, `vbpd`, `mcso`, `lcso`, `uscg`, `noose`. When going on duty, the player joins the agency of the nearest station and wears its first uniform, unless they picked one in the locker.

## Events

Listen with `vise.events.on("leonida_responder:<name>", function(payload) ... end)`.

| Event | Payload |
|---|---|
| `ready` | `{ version }` |
| `callouts_changed` | `{ pack, count }` |
| `duty` | `{ on, agency }` |
| `call_offered` | `{ id, title, pack }` |
| `call_started` | `{ id, title, pack }` |
| `call_ended` | `{ id, title, pack, seconds }` |
| `arrest` | `{ lawful }` |
| `booked` | `{ name, charges = { { text, proven } } }` |
| `ticket` | `{ upheld }` |
| `release` | `{ how }`: `"clean"`, `"warn"` or `"bad"` |
| `pursuit_ended` | `{}` |

Payloads are copies. Don't call game natives inside a listener: set a flag and act on your next tick.

## Licence

Leonida First Responder is GPL-3.0. The example pack is part of it, under the same licence.
