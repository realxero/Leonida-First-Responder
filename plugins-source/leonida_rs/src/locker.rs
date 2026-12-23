//! The locker room's native work: weapons off, armour, first aid, ammo, the patrol car (repair, fuel, bring)
//! and the pump check. Money, menus, weapon hand-out (leonida_native reads VISE storage) stay in
//! lib/leonida_responder/carriere/locker.luau. Same natives, signatures and log texts as there.
//!
//! lp.rs.locker.clear "<ped> <why>"
//! lp.rs.locker.kit "<job> <ped> <armour 0|1> <heal 0|1> <ammo key:qty,...|->" (job 0 = no answer wanted)
//!     -> lp.rs.locker.healed "<job> <health> <max health>"; later lp.rs.locker.armour "<max>"
//! lp.rs.locker.repair "<veh>", lp.rs.locker.fuel "<veh>"
//! lp.rs.locker.bring "<job> <veh> <me>" -> lp.rs.locker.brought "<job> <0|1>"
//! lp.rs.locker.pump "<me>" -> lp.rs.locker.pumped "<0|1>"
use crate::common::*;
use crate::ffi::Host;

// Called by hash on purpose (VISE has wrong names for these), as C.ARMOUR_* / C.VITAL_* on the Luau side.
pub const ARMOUR_PROFILE: u64 = 0x3A50383585BB93AA;
pub const VITAL_MAX: u64 = 0x9B2B5774602469A3;
pub const VITAL_GET: u64 = 0x8A0D044446E8FB87;
pub const VITAL_SET: u64 = 0xC3357AF4A6E5DEC9;
const PLAYER_ARMOUR: u64 = 0xA15C4005; // standard_player_armour
const ARMOUR: u64 = 1;
const ARMOUR_WAIT_S: f64 = 0.75;
const ARMOUR_TRIES: u32 = 5;
const PUMP_M: f32 = 2.5;
const BRING_BACK_M: f32 = 8.0;
// same list as C.PUMP_MODELS
const PUMPS: [u64; 9] = [
    0x6a61e4423a0a6a79,
    0x71b4f0705e39aee7,
    0x9be05f1d13c82519,
    0x8333f4b84ae5634e,
    0xf2556000a1aab612,
    0x7b264d1a2b57ec04,
    0x21cba98b08ac645f,
    0xc3a5c99056006201,
    0x7db8c4d4a2163e56,
];

#[derive(Clone, Copy)]
struct Natives {
    exists: u64,
    coords: u64,
    forward: u64,
    remove_weapons: u64,
    remove_ammo: u64,
    set_health: u64,
    health: u64,
    max_health: u64,
    total_armour: u64,
    has_weapon: u64,
    carrying: u64,
    ammo_type: u64,
    set_ammo: u64,
    refill: u64,
    fixed: u64,
    dirt: u64,
    engine_health: u64,
    body_health: u64,
    petrol: u64,
    mission: u64,
    set_coords: u64,
    heading: u64,
    on_ground: u64,
    freeze: u64,
    lock: u64,
    object_at: u64,
}

#[derive(Debug, PartialEq)]
pub enum Cmd {
    Clear(Entity, String),
    Kit { job: u32, ped: Entity, armour: bool, heal: bool, ammo: Vec<(u32, u32)> },
    Repair(Entity),
    Fuel(Entity),
    Bring { job: u32, car: Entity, me: Entity },
    Pump(Entity),
}

fn ammo_list(text: &str) -> Option<Vec<(u32, u32)>> {
    if text == "-" {
        return Some(Vec::new());
    }
    text.split(',')
        .map(|one| {
            let (key, qty) = one.split_once(':')?;
            Some((u32::from_str_radix(key, 16).ok()?, qty.parse().ok()?))
        })
        .collect()
}

pub fn parse(name: &str, text: &str) -> Option<Cmd> {
    let mut it = text.split_ascii_whitespace();
    let flag = |s: &str| match s {
        "0" => Some(false),
        "1" => Some(true),
        _ => None,
    };
    Some(match name.strip_prefix("lp.rs.locker.")? {
        "clear" => {
            let (ped, why) = text.split_once(' ')?;
            Cmd::Clear(handle(ped)?, why.to_string())
        }
        "kit" => Cmd::Kit {
            job: it.next()?.parse().ok()?,
            ped: handle(it.next()?)?,
            armour: flag(it.next()?)?,
            heal: flag(it.next()?)?,
            ammo: ammo_list(it.next()?)?,
        },
        "repair" => Cmd::Repair(handle(text)?),
        "fuel" => Cmd::Fuel(handle(text)?),
        "bring" => Cmd::Bring { job: it.next()?.parse().ok()?, car: handle(it.next()?)?, me: handle(it.next()?)? },
        "pump" => Cmd::Pump(handle(text)?),
        _ => return None,
    })
}

/// Fire and forget, like Lua's `call`.
fn run(host: &Host, hash: u64, args: &[u64]) -> [u64; 4] {
    invoke(host, hash, args).unwrap_or_default()
}

fn float(slot: u64) -> f32 {
    f32::from_bits(slot as u32)
}

fn f(v: f32) -> u64 {
    u64::from(v.to_bits())
}

fn int(host: &Host, hash: u64, e: Entity) -> String {
    invoke(host, hash, &e).map_or("nil".into(), |r| (r[0] as i32).to_string())
}

fn log_line(host: &Host, msg: &str) {
    log(host, &format!("leonida_rs: {msg}"));
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    wanted: Vec<Cmd>,
    /// (ped, seconds left, tries left)
    armour: Option<(Entity, f64, u32)>,
    /// A native refused: armour stays off until the script reloads.
    armour_off: bool,
    /// Cars filled last tick: their minimum level goes back to 0.
    filled: Vec<Entity>,
}

impl State {
    fn exists(&self, host: &Host, n: &Natives, e: Entity) -> bool {
        run(host, n.exists, &e)[0] & 0xFF != 0
    }

    fn pos(host: &Host, n: &Natives, e: Entity) -> Option<[f32; 3]> {
        let r = invoke(host, n.coords, &[e[0], e[1], 1])?;
        Some([float(r[0]), float(r[0] >> 32), float(r[1])])
    }

    fn vital(&mut self, host: &Host, hash: u64, ped: Entity, index: u64) -> Option<f32> {
        let r = invoke(host, hash, &[ped[0], ped[1], index]);
        if r.is_none() {
            self.armour_off = true;
        }
        r.map(|r| float(r[0]))
    }

    fn fill_armour(&mut self, host: &Host, n: &Natives, ped: Entity, tries: u32) {
        let max = self.vital(host, VITAL_MAX, ped, ARMOUR).unwrap_or(0.0);
        if max <= 0.0 && tries > 0 && !self.armour_off {
            self.armour = Some((ped, 1.0, tries - 1));
            return;
        }
        if max > 0.0 && invoke(host, VITAL_SET, &[ped[0], ped[1], f(max), ARMOUR]).is_none() {
            self.armour_off = true;
        }
        let mut all = Vec::new();
        for i in 0..6 {
            let text = |v: Option<f32>| v.map_or("nil".into(), |v| v.to_string());
            let now = text(self.vital(host, VITAL_GET, ped, i));
            all.push(format!("{i}={now}/{}", text(self.vital(host, VITAL_MAX, ped, i))));
        }
        let total = invoke(host, n.total_armour, &ped).map_or("nil".into(), |r| float(r[0]).to_string());
        let off = if self.armour_off { " (off after an error)" } else { "" };
        log_line(host, &format!("locker: vitals {}, total armour {total}{off}", all.join(" ")));
        send(host, "lp.rs.locker.armour", &format!("\"{max}\""));
    }

    fn command(&mut self, host: &Host, n: &Natives, cmd: Cmd) {
        match cmd {
            Cmd::Clear(ped, why) => {
                // carry classes 1 to 5 (1.0.2.1 has no REMOVE_ALL_PED_WEAPONS), then the ammo
                let ok: Vec<String> = (1..=5)
                    .map(|cat| invoke(host, n.remove_weapons, &[ped[0], ped[1], cat, 0]).is_some().to_string())
                    .collect();
                let ammo = invoke(host, n.remove_ammo, &ped).is_some();
                log_line(host, &format!("{why}: weapons cleared (classes 1-5: {}; ammo {ammo})", ok.join(", ")));
            }
            Cmd::Kit { job, ped, armour, heal, ammo } => {
                if armour && !self.armour_off {
                    if invoke(host, ARMOUR_PROFILE, &[ped[0], ped[1], PLAYER_ARMOUR]).is_some() {
                        self.armour = Some((ped, ARMOUR_WAIT_S, ARMOUR_TRIES));
                    } else {
                        self.armour_off = true;
                        log_line(host, "locker: armour profile failed, armour is off");
                    }
                }
                if heal {
                    if let Some(max) = invoke(host, n.max_health, &ped).map(|r| r[0] as i32).filter(|&m| m > 0) {
                        run(host, n.set_health, &[ped[0], ped[1], max as u64, 0, 0, 0, 0]);
                    }
                }
                if !ammo.is_empty() {
                    // the reserve of every duty weapon carried, then the magazine in the hand
                    for &(key, qty) in &ammo {
                        let key = u64::from(key);
                        let has = run(host, n.has_weapon, &[ped[0], ped[1], key, 0, 0])[0] & 0xFF != 0
                            || run(host, n.carrying, &[ped[0], ped[1], key])[0] & 0xFF != 0;
                        if !has {
                            continue;
                        }
                        let kind = run(host, n.ammo_type, &[ped[0], ped[1], key])[0] & 0xFFFF_FFFF;
                        if kind != 0 {
                            run(host, n.set_ammo, &[ped[0], ped[1], kind, u64::from(qty), 0]);
                        }
                    }
                    run(host, n.refill, &ped);
                }
                if job != 0 {
                    let status = format!("\"{job} {} {}\"", int(host, n.health, ped), int(host, n.max_health, ped));
                    send(host, "lp.rs.locker.healed", &status);
                }
            }
            Cmd::Repair(car) => {
                if !self.exists(host, n, car) {
                    return;
                }
                let state = |when: &str| {
                    let health = |hash| invoke(host, hash, &car).map_or("nil".into(), |r| float(r[0]).to_string());
                    let (engine, body): (String, String) = (health(n.engine_health), health(n.body_health));
                    let id = car[0].swap_bytes(); // the first 16 digits of V.hex
                    log_line(host, &format!("locker: repair {when}, car {id:016x}, engine {engine}, body {body}"));
                };
                state("before");
                run(host, n.fixed, &car);
                run(host, n.dirt, &[car[0], car[1], f(0.0)]);
                state("after");
            }
            Cmd::Fuel(car) => {
                if self.exists(host, n, car) {
                    run(host, n.petrol, &[car[0], car[1], f(1.0)]);
                    self.filled.push(car);
                }
            }
            Cmd::Bring { job, car, me } => {
                let placed = self.bring(host, n, car, me);
                send(host, "lp.rs.locker.brought", &format!("\"{job} {}\"", u8::from(placed)));
            }
            Cmd::Pump(me) => {
                let at = Self::pos(host, n, me).is_some_and(|p| {
                    let v = vec3(p);
                    // a refusing native means: refuel anywhere at the station
                    PUMPS.iter().any(|&model| {
                        invoke(host, n.object_at, &[v[0], v[1], f(PUMP_M), model, 0]).is_none_or(|r| r[0] & 0xFF != 0)
                    })
                });
                send(host, "lp.rs.locker.pumped", if at { "\"1\"" } else { "\"0\"" });
            }
        }
    }

    /// The car goes 8 m behind the player, unlocked and snapped to the road.
    fn bring(&self, host: &Host, n: &Natives, car: Entity, me: Entity) -> bool {
        if !self.exists(host, n, car) {
            return false;
        }
        let (Some(p), Some(r)) = (Self::pos(host, n, me), invoke(host, n.forward, &me)) else { return false };
        let (fx, fy) = (float(r[0]), float(r[0] >> 32));
        let to = vec3([p[0] - fx * BRING_BACK_M, p[1] - fy * BRING_BACK_M, p[2] + 0.2]);
        run(host, n.mission, &[car[0], car[1], 1, 1]);
        run(host, n.set_coords, &[car[0], car[1], to[0], to[1], 0, 0, 0, f(0.0)]);
        run(host, n.heading, &[car[0], car[1], f((-fx).atan2(fy).to_degrees())]);
        run(host, n.on_ground, &[car[0], car[1], 0, 0, 0]);
        run(host, n.freeze, &[car[0], car[1], 0]);
        run(host, n.lock, &[car[0], car[1], 1]);
        true
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "locker"
    }

    fn events(&self) -> &'static [&'static str] {
        &[
            "lp.rs.locker.reset",
            "lp.rs.locker.clear",
            "lp.rs.locker.kit",
            "lp.rs.locker.repair",
            "lp.rs.locker.fuel",
            "lp.rs.locker.bring",
            "lp.rs.locker.pump",
        ]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            forward: resolve(host, "ENTITY::GET_ENTITY_FORWARD_VECTOR")?,
            remove_weapons: resolve(host, "WEAPON::_REMOVE_ALL_PED_WEAPONS_OF_CATEGORY")?,
            remove_ammo: resolve(host, "WEAPON::_REMOVE_ALL_PED_AMMO")?,
            set_health: resolve(host, "ENTITY::SET_ENTITY_HEALTH")?,
            health: resolve(host, "ENTITY::GET_ENTITY_HEALTH")?,
            max_health: resolve(host, "ENTITY::GET_ENTITY_MAX_HEALTH")?,
            total_armour: resolve(host, "PED::_GET_PED_TOTAL_ARMOUR")?,
            has_weapon: resolve(host, "WEAPON::HAS_PED_GOT_WEAPON")?,
            carrying: resolve(host, "WEAPON::IS_PED_CARRYING_WEAPON")?,
            ammo_type: resolve(host, "WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON")?,
            set_ammo: resolve(host, "WEAPON::SET_PED_AMMO_BY_TYPE")?,
            refill: resolve(host, "WEAPON::_REFILL_AMMO_IN_CURRENT_PED_WEAPON")?,
            fixed: resolve(host, "VEHICLE::SET_VEHICLE_FIXED")?,
            dirt: resolve(host, "VEHICLE::SET_VEHICLE_DIRT_LEVEL")?,
            engine_health: resolve(host, "VEHICLE::GET_VEHICLE_ENGINE_HEALTH")?,
            body_health: resolve(host, "VEHICLE::GET_VEHICLE_BODY_HEALTH")?,
            petrol: resolve(host, "VEHICLE::_SET_MIN_PETROL_LEVEL_FRACTION")?,
            mission: resolve(host, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY")?,
            set_coords: resolve(host, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET")?,
            heading: resolve(host, "ENTITY::SET_ENTITY_HEADING")?,
            on_ground: resolve(host, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY")?,
            freeze: resolve(host, "ENTITY::FREEZE_ENTITY_POSITION")?,
            lock: resolve(host, "VEHICLE::SET_VEHICLE_DOORS_LOCKED")?,
            object_at: resolve(host, "OBJECT::DOES_OBJECT_OF_TYPE_EXIST_AT_COORDS")?,
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        if name == "lp.rs.locker.reset" {
            // fuel cars stay listed: their level still has to go back
            self.wanted.clear();
            self.armour = None;
            self.armour_off = false;
        } else if let Some(cmd) = parse(name, text) {
            self.wanted.push(cmd);
        } else {
            log(host, "leonida_rs: bad locker request ignored");
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let Some(n) = self.natives else { return };
        for car in std::mem::take(&mut self.filled) {
            if self.exists(host, &n, car) {
                run(host, n.petrol, &[car[0], car[1], f(0.0)]);
            }
        }
        if let Some((ped, wait, tries)) = self.armour.take() {
            if wait > dt {
                self.armour = Some((ped, wait - dt, tries));
            } else if self.exists(host, &n, ped) {
                self.fill_armour(host, &n, ped, tries);
            }
        }
        for cmd in std::mem::take(&mut self.wanted) {
            self.command(host, &n, cmd);
        }
    }
}
