//! The watch step for an officer in the player's ped group: join check, wheel guard, boarding help,
//! attack on the player. Setup and release stay in lib/leonida_responder/renforts/group.luau (callers need their
//! result at once). Luau sends one check after its own handle checks; we run exactly one step for it.
use crate::common::*;
use crate::ffi::Host;

// same values as C.GROUP_* on the Luau side
const CHECK_S: f64 = 0.25;
const BOARD_WAIT_S: f64 = 3.0;
const BOARD_AGAIN_S: f64 = 6.0;
const BOARD_WARP_S: f64 = 18.0;
const BOARD_MAX_M: f32 = 45.0;
const SEATS: [u64; 3] = [0, 1, 2];
/// By hash on purpose, as C.SEAT_FREE_NATIVE: the profile name IS_VEHICLE_SEAT_FREE is another native.
pub const SEAT_FREE: u64 = 0x355B131B1FAD3E4E;

const ZERO: Entity = [0, 0];

#[derive(Clone, Copy)]
struct Natives {
    group_index: u64,
    coords: u64,
    vehicle: u64,
    driver: u64,
    exists: u64,
    speed: u64,
    into: u64,
    combat: u64,
    clear: u64,
    /// Missing only costs the enter order.
    enter: Option<u64>,
}

/// "<ped> <me> <group> <confirm> <held> <board> <seconds since join> <report>"
pub struct Check {
    pub ped: Entity,
    pub me: Entity,
    pub group: Entity,
    pub confirm: bool,
    pub held: bool,
    pub board: bool,
    pub age: f64,
    pub report: bool,
}

pub fn parse(text: &str) -> Option<Check> {
    let mut it = text.split_ascii_whitespace();
    let ped = handle(it.next()?)?;
    let me = handle(it.next()?)?;
    let group = handle(it.next()?)?;
    let mut num = || it.next()?.parse::<f64>().ok().filter(|v| v.is_finite());
    Some(Check {
        ped,
        me,
        group,
        confirm: num()? != 0.0,
        held: num()? != 0.0,
        board: num()? != 0.0,
        age: num()?,
        report: num()? != 0.0,
    })
}

#[derive(Default)]
struct Memory {
    wheel_car: Option<Entity>,
    wheel_t: f64,
    place: &'static str,
    board_t: f64,
    orders: u32,
    since_order: f64,
    seat: Option<u64>,
    no_seat: bool,
    warped: bool,
}

/// Only for the natives whose refusal switches the group off in Lua too (its `ask`).
fn must(host: &Host, hash: u64, args: &[u64]) -> Result<[u64; 4], &'static str> {
    invoke(host, hash, args).ok_or("failed")
}

/// Everything else: a refusal reads as zero / false / nothing, like Lua's `call`.
fn run(host: &Host, hash: u64, args: &[u64]) -> [u64; 4] {
    invoke(host, hash, args).unwrap_or_default()
}

fn yes(r: [u64; 4]) -> bool {
    r[0] & 0xFF != 0
}

fn float(slot: u64) -> f32 {
    f32::from_bits(slot as u32)
}

/// Infinity when a position cannot be read, as dist_between does.
fn distance(host: &Host, n: &Natives, a: Entity, b: Entity) -> f32 {
    let pos = |e: Entity| {
        invoke(host, n.coords, &[e[0], e[1], 1]).map(|r| [float(r[0]), float(r[0] >> 32), float(r[1])])
    };
    let (Some(a), Some(b)) = (pos(a), pos(b)) else { return f32::INFINITY };
    ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2) + (a[2] - b[2]).powi(2)).sqrt()
}

/// The car the ped is in (or getting into), fresh from the game.
fn vehicle(host: &Host, n: &Natives, ped: Entity) -> Option<Entity> {
    let r = run(host, n.vehicle, &[ped[0], ped[1], 0]);
    let car = [r[0], r[1]];
    (car != ZERO && yes(run(host, n.exists, &car))).then_some(car)
}

fn drives(host: &Host, n: &Natives, car: Entity, ped: Entity) -> bool {
    let r = run(host, n.driver, &car);
    [r[0], r[1]] == ped
}

/// Err is the code Luau releases the officer with.
// shortcut: Luau checked the handles one frame ago; one deleted in between is not caught (as with
// teleport). If a check ever faults, keep a list of deleted handles here.
fn watch(host: &Host, n: &mut Natives, m: &mut Memory, c: &Check) -> Result<(), &'static str> {
    let (ped, me) = (c.ped, c.me);
    if c.confirm {
        let r = must(host, n.group_index, &ped)?;
        if [r[0], r[1]] != c.group {
            return Err("notjoined");
        }
        log(host, "leonida_rs: group: the game confirms the officer is in the group");
    }
    let d = distance(host, n, me, ped);

    // the wheel: asked from the officer's side, so no native ever gets the remembered car
    let my_car = vehicle(host, n, me);
    let at_wheel = my_car.filter(|&car| drives(host, n, car, me));
    let car = vehicle(host, n, ped);
    if let Some(mine) = at_wheel {
        if m.wheel_car != Some(mine) {
            log(host, &format!("leonida_rs: group: the player is at the wheel, officer {d:.1} m away"));
        }
        m.wheel_car = Some(mine);
        m.wheel_t = 0.0;
    } else if let Some(last) = m.wheel_car {
        m.wheel_t += CHECK_S;
        if car == Some(last) && drives(host, n, last, ped) {
            log(host, &format!("leonida_rs: group: BAD: the officer sits at the wheel {:.1} s after the player did", m.wheel_t));
            return Err("wheel");
        } else if m.wheel_t > 10.0 {
            m.wheel_car = None;
        }
    }

    let place = match car {
        None => "on foot",
        Some(_) if car == my_car => "in the player's car",
        Some(_) => "in another car",
    };
    if place != m.place {
        log(host, &format!("leonida_rs: group: officer {place} ({d:.1} m, {:.0} s after the join)", c.age));
        m.place = place;
    }

    // boarding help: player at the wheel of a slow car, officer on foot nearby
    let mut target = None;
    if let (Some(mine), None, false) = (at_wheel, car, c.held)
        && distance(host, n, ped, mine) <= BOARD_MAX_M
        && float(run(host, n.speed, &mine)[0]) < 4.0
    {
        target = Some(mine);
    }
    match target {
        None => {
            if m.board_t >= BOARD_WAIT_S && my_car.is_some() && car == my_car {
                log(host, &format!("leonida_rs: group: boarding help worked after {:.0} s ({} orders)", m.board_t, m.orders));
            }
            *m = Memory { wheel_car: m.wheel_car, wheel_t: m.wheel_t, place: m.place, ..Memory::default() };
        }
        Some(mine) => board(host, n, m, c, mine),
    }

    if yes(must(host, n.combat, &[ped[0], ped[1], me[0], me[1]])?) {
        log(host, "leonida_rs: group: BAD: the officer attacks the player");
        run(host, n.clear, &[ped[0], ped[1], 0, 0]);
        return Err("attack");
    }
    if c.report {
        log(host, &format!("leonida_rs: group: officer {place}, {d:.1} m away"));
    }
    Ok(())
}

fn board(host: &Host, n: &mut Natives, m: &mut Memory, c: &Check, car: Entity) {
    let ped = c.ped;
    m.board_t += CHECK_S;
    m.since_order += CHECK_S;
    if m.board_t >= BOARD_WAIT_S && (m.orders == 0 || (m.orders < 3 && m.since_order >= BOARD_AGAIN_S)) {
        let mut seat = None;
        for s in SEATS {
            if yes(run(host, SEAT_FREE, &[car[0], car[1], s])) {
                seat = Some(s);
                break;
            }
        }
        match seat {
            None => {
                if !m.no_seat {
                    m.no_seat = true;
                    log(host, "leonida_rs: group: boarding help: no free passenger seat in the player's car");
                }
            }
            Some(s) => {
                m.seat = seat;
                m.since_order = 0.0;
                m.orders += 1;
                let args = [ped[0], ped[1], car[0], car[1], 10000, s, u64::from(2.0f32.to_bits()), 1];
                // without the order (switched off) the count still runs, so the officer gets seated
                let ok = c.board && n.enter.is_some_and(|h| invoke(host, h, &args).is_some());
                if c.board && !ok {
                    n.enter = None;
                }
                let d = distance(host, n, ped, car);
                log(host, &format!(
                    "leonida_rs: group: boarding help: officer {d:.1} m from the car still on foot after {:.0} s, enter order {} for seat {s} ({ok})",
                    m.board_t, m.orders
                ));
            }
        }
    }
    if let (Some(s), false) = (m.seat, m.warped)
        && m.board_t >= BOARD_WARP_S
    {
        m.warped = true;
        let ok = invoke(host, n.into, &[ped[0], ped[1], car[0], car[1], s]).is_some();
        log(host, &format!("leonida_rs: group: boarding help: no entry after {:.0} s, officer seated directly in seat {s} ({ok})", m.board_t));
    }
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    wanted: Option<Check>,
    memory: Memory,
    answered: bool,
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "group"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.group.check", "lp.rs.group.reset"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            group_index: resolve(host, "PED::GET_PED_GROUP_INDEX")?,
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            vehicle: resolve(host, "PED::GET_VEHICLE_PED_IS_USING")?,
            driver: resolve(host, "VEHICLE::GET_DRIVER_OF_VEHICLE")?,
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            speed: resolve(host, "ENTITY::GET_ENTITY_SPEED")?,
            into: resolve(host, "PED::SET_PED_INTO_VEHICLE")?,
            combat: resolve(host, "PED::IS_PED_IN_COMBAT")?,
            clear: resolve(host, "TASK::CLEAR_PED_TASKS_IMMEDIATELY")?,
            enter: resolve(host, "TASK::TASK_ENTER_VEHICLE").ok(),
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        if name == "lp.rs.group.reset" {
            // released, held or another officer: forget, no native
            self.wanted = None;
            self.memory = Memory::default();
            self.answered = false;
        } else if let Some(check) = parse(text) {
            self.wanted = Some(check);
        } else {
            log(host, "leonida_rs: group: bad check ignored");
        }
    }

    fn tick(&mut self, host: &Host, _dt: f64) {
        let (Some(natives), Some(check)) = (self.natives.as_mut(), self.wanted.take()) else { return };
        if !self.answered {
            self.answered = true;
            log(host, "leonida_rs: group: the plugin is watching the officer");
        }
        if let Err(code) = watch(host, natives, &mut self.memory, &check) {
            // Luau matches the officer by the same hex it sent
            let hex = format!("{:016x}{:016x}", check.ped[0].swap_bytes(), check.ped[1].swap_bytes());
            send(host, "lp.rs.group.out", &format!("\"{hex} {code}\""));
            self.memory = Memory::default();
        }
    }
}
