//! The Hamlet PD gate as a remote control, and the test tool that found it: it reads the game's door list and logs
//! which doors changed since the last press.
//! Game 1.0.2.1 only. Unverified natives, user-approved 2026-12-19.
use crate::common::*;
use crate::ffi::Host;
use std::collections::HashMap;
use std::ffi::c_void;

const GET_DOOR_OPEN_RATIO: u64 = 0x568293CB26F4DBBC;
const IS_LOCKED_DOOR: u64 = 0x3ADEA79DDF95AD81;
/// RVA of the pointer to the door pool.
const DOOR_POOL_RVA: usize = 0x7C2_2DF0;
const PER_TICK: usize = 32;
const SET_DOOR_OPEN_RATIO: u64 = 0xD86113579EC79365;
/// Found in game with the probe on 2026-12-19.
const GATE_DOOR: u64 = 0xE9ED_5E30_D6A4_54D7;
const GATE_AT: [f32; 2] = [-2684.6, -3561.5];
const REMOTE_M: f32 = 30.0;
// the game exe of 1.0.2.1, same fingerprint as leonida_native
const IMAGE_SIZE: u32 = 0x0B06_D000;
const TIMESTAMP: u32 = 0x6AF7_83D4;

#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetModuleHandleW(name: *const u16) -> *const u8;
    fn VirtualQuery(at: usize, info: *mut Region, len: usize) -> usize;
    fn GetCurrentProcess() -> *mut c_void;
    fn ReadProcessMemory(process: *mut c_void, at: usize, out: *mut c_void, len: usize, read: *mut usize) -> i32;
}

/// A read that returns None instead of faulting on a bad address.
fn read<T: Copy + Default>(at: usize) -> Option<T> {
    let mut out = T::default();
    let mut done = 0;
    let len = size_of::<T>();
    let ok = unsafe { ReadProcessMemory(GetCurrentProcess(), at, (&raw mut out).cast(), len, &mut done) };
    (ok != 0 && done == len).then_some(out)
}

#[repr(C)]
#[derive(Default)]
struct Region {
    base: usize,
    allocation: usize,
    allocation_protect: u32,
    partition: u16,
    size: usize,
    state: u32,
    protect: u32,
    kind: u32,
}

fn is_game(base: usize) -> bool {
    let Some(nt) = read::<u32>(base + 0x3C).filter(|&at| read::<u16>(base) == Some(0x5A4D) && at <= 0x1000) else {
        return false;
    };
    let nt = base + nt as usize;
    read::<u32>(nt) == Some(0x4550) && read(nt + 8) == Some(TIMESTAMP) && read(nt + 0x50) == Some(IMAGE_SIZE)
}

/// The game image. Under a launcher it is not the main module: then every mapping is checked.
fn image_base() -> Option<usize> {
    let main = unsafe { GetModuleHandleW(std::ptr::null()) } as usize;
    if is_game(main) {
        return Some(main);
    }
    let (mut at, mut r) = (0x1_0000, Region::default());
    while unsafe { VirtualQuery(at, &mut r, size_of::<Region>()) } != 0 {
        // committed start of an allocation
        if r.state == 0x1000 && r.allocation == r.base && is_game(r.base) {
            return Some(r.base);
        }
        let next = r.base + r.size;
        if next <= at {
            break;
        }
        at = next;
    }
    None
}

/// Door ids in the pool at `pool`: items, item size, capacity, per-slot flags and the "in use" mask.
fn door_ids(pool: usize) -> Option<Vec<u64>> {
    let items: usize = read(pool)?;
    let size: u32 = read(pool + 0x8)?;
    let cap: u32 = read(pool + 0xC)?;
    let flags: usize = read(pool + 0x28)?;
    let mask: u32 = read(pool + 0x30)?;
    if !(0x38..=0x1000).contains(&size) || cap > 0x2_0000 || mask == 0 {
        return None;
    }
    let mut ids = Vec::new();
    for i in 0..cap as usize {
        if !read::<u32>(flags + i * 4)? & mask != 0 {
            continue;
        }
        let item = items + i * size as usize;
        // bit 1 of byte 0x22: being deleted
        if read::<u8>(item + 0x22)? & 2 == 0 {
            ids.push(read::<u64>(item + 0x10)?);
        }
    }
    Some(ids)
}

/// (open ratio in percent, locked)
type Door = (i32, bool);

#[derive(Default)]
pub struct State {
    ids: Vec<u64>,
    next: usize,
    now: HashMap<u64, Door>,
    before: HashMap<u64, Door>,
    wanted: bool,
    coords: u64,
    toggle: Option<Entity>,
    /// Seconds until the ratio is logged again: shows whether the game closes the gate by itself.
    check_s: f64,
}

/// Script tick only: opens a closed gate, closes an open one. Err is the log line.
fn toggle(host: &Host, coords: u64, me: Entity) -> Result<String, String> {
    let r = invoke(host, coords, &[me[0], me[1], 1]).ok_or("no player position")?;
    let at = [f32::from_bits(r[0] as u32), f32::from_bits((r[0] >> 32) as u32)];
    let away = (at[0] - GATE_AT[0]).hypot(at[1] - GATE_AT[1]);
    if away > REMOTE_M {
        return Err(format!("too far from the gate ({away:.0} m)"));
    }
    let (percent, _) = door(host, GATE_DOOR).ok_or("the host refused a native")?;
    let target: f32 = if percent < 50 { 1.0 } else { 0.0 };
    // door, open ratio, two false flags
    invoke(host, SET_DOOR_OPEN_RATIO, &[GATE_DOOR, u64::from(target.to_bits()), 0, 0]).ok_or("the host refused to set the gate")?;
    Ok(format!("{percent}% -> {:.0}%", target * 100.0))
}

fn door(host: &Host, id: u64) -> Option<Door> {
    let ratio = f32::from_bits(invoke(host, GET_DOOR_OPEN_RATIO, &[id])?[0] as u32);
    let locked = invoke(host, IS_LOCKED_DOOR, &[id])?[0] & 0xFF != 0;
    Some(((ratio * 100.0) as i32, locked))
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "gate"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.gate", "lp.rs.gate.toggle"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.coords = resolve(host, "ENTITY::GET_ENTITY_COORDS")?;
        Ok(())
    }

    /// Toggle payload: the player's 32 hex handle.
    fn event(&mut self, _host: &Host, name: &str, text: &str) {
        if name == "lp.rs.gate.toggle" {
            self.toggle = handle(text);
        } else {
            self.wanted = true;
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        if let Some(me) = self.toggle.take() {
            match toggle(host, self.coords, me) {
                Ok(done) => {
                    log(host, &format!("leonida_rs: gate: remote {done}"));
                    self.check_s = 4.0;
                }
                Err(why) => log(host, &format!("leonida_rs: gate: remote: {why}")),
            }
        }
        if self.check_s > 0.0 {
            self.check_s -= dt;
            if self.check_s <= 0.0 {
                if let Some((percent, _)) = door(host, GATE_DOOR) {
                    log(host, &format!("leonida_rs: gate: 4 s later {percent}%"));
                }
            }
        }
        if self.wanted {
            self.wanted = false;
            let Some(base) = image_base() else {
                log(host, "leonida_rs: gate: game image not found (wrong game version?)");
                return;
            };
            let pool = read::<usize>(base + DOOR_POOL_RVA);
            match pool.and_then(door_ids) {
                Some(ids) => {
                    log(host, &format!("leonida_rs: gate: {} doors in the list", ids.len()));
                    (self.ids, self.next) = (ids, 0);
                    self.now.clear();
                }
                None => {
                    let p = pool.unwrap_or(0);
                    log(host, &format!(
                        "leonida_rs: gate: door list not readable: base {base:X} pool {p:X} size {:?} cap {:?} mask {:?}",
                        read::<u32>(p + 0x8), read::<u32>(p + 0xC), read::<u32>(p + 0x30)
                    ));
                }
            }
        }
        if self.ids.is_empty() {
            return;
        }
        for &id in self.ids.iter().skip(self.next).take(PER_TICK) {
            let Some(d) = door(host, id) else {
                log(host, "leonida_rs: gate: the host refused a native, scan stopped");
                self.ids.clear();
                return;
            };
            self.now.insert(id, d);
        }
        self.next += PER_TICK;
        if self.next < self.ids.len() {
            return;
        }
        let changed: Vec<_> = self.now.iter().filter(|(id, d)| self.before.get(id).is_some_and(|b| b != *d)).collect();
        // the VISE log drops lines past 16 per tick
        for (id, d) in changed.iter().take(12) {
            let b = self.before[id];
            log(host, &format!("leonida_rs: gate: door {id:016X} ratio {}% -> {}%, locked {} -> {}", b.0, d.0, b.1, d.1));
        }
        log(host, &format!("leonida_rs: gate scan done, {} read, {} changed", self.now.len(), changed.len()));
        self.before = std::mem::take(&mut self.now);
        self.ids.clear();
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn walks_a_pool_and_survives_a_bad_one() {
        let mut items = [[0u64; 8]; 3]; // 0x40 bytes each, id at 0x10
        (items[0][2], items[1][2], items[2][2]) = (11, 22, 33);
        items[2][4] = 2 << 16; // byte 0x22: being deleted
        let flags: [u32; 3] = [0x100, 0, 0x100];
        #[repr(C)]
        struct Pool(usize, u32, u32, [u64; 3], usize, u32);
        let pool = Pool(items.as_ptr() as usize, 0x40, 3, [0; 3], flags.as_ptr() as usize, 0x100);
        assert_eq!(super::door_ids(&raw const pool as usize), Some(vec![11]));
        assert_eq!(super::door_ids(8), None);
        // the test exe is not the game: the walk over all mappings ends and finds nothing
        assert_eq!(super::image_base(), None);
    }
}
