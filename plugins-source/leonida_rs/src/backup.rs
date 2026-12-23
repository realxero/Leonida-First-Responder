//! Driving of a manned backup unit: light bar, patrol and approach, pursuit, securing the lane, parking.
//! Requesting, spawning, road points, the officer's group time, release and radio stay in
//! lib/leonida_responder/renforts/backup.luau. Luau sends one step per unit after its own handle checks; we run
//! exactly one step for it and report only what changes the unit's phase.
use crate::common::*;
use crate::ffi::Host;

// same values as on the Luau side (C.STYLE_*, C.BACKUP_*, C.CRUISE_*, C.RING_*, C.LANE_*, C.RAM_*, C.BOOST_M_S)
const STYLE_NORMAL: u64 = 786603;
const STYLE_RUSHED: u64 = 1074528293;
const ARRIVE_M: f32 = 15.0;
const CRUISE_M: f32 = 80.0;
const CRUISE_MAX_S: f64 = 6.0;
const RING_MAX_S: f64 = 25.0;
const RING_PASSED_M: f32 = 20.0;
const RING_SPEED: f32 = 12.0;
const LANE_BEHIND_M: f32 = 8.0;
const LANE_ARRIVE_M: f32 = 14.0;
const LANE_BEHIND_MINE_M: f32 = 7.0;
/// Sideways off the player's car, towards the traffic.
const LANE_SHIFT_M: f32 = 1.5;
const LANE_MAX_DRIVE_S: f64 = 35.0;
const RAM_M: f32 = 35.0;
const RAM_SPEED: f32 = 40.0;
const BOOST_M_S: f32 = 40.0;

const TASKS: [&str; 7] = ["assist", "chase", "chase2", "lane", "assist2", "assist3", "swat"];
/// The AI groups we use, in the bit order of the step's last field (V.ai_off).
const GROUPS: [&str; 4] = ["pull", "chase", "ram", "skill"];
const PULL: usize = 0;
const CHASE: usize = 1;
const RAM: usize = 2;
const SKILL: usize = 3;

const PURSUIT: u32 = 1;
const FOOT: u32 = 2;
const RING: u32 = 4;
const AHEAD: u32 = 8;
const RECRUITED: u32 = 16;
const REJOIN: u32 = 32;
const RETASK: u32 = 64;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Phase {
    Lights,
    Cruise,
    Drive,
    Scene,
}

/// "<task> <phase> <car> <ped> <me> <mine> <last> <suspect car> <suspect> <flags> <phase s> <dt> <off>"
#[derive(Clone, Copy)]
pub struct Step {
    pub task: usize,
    pub phase: Phase,
    pub car: Entity,
    pub ped: Entity,
    pub me: Entity,
    pub mine: Option<Entity>,
    pub last: Option<Entity>,
    pub veh: Option<Entity>,
    pub driver: Option<Entity>,
    pub flags: u32,
    pub t: f64,
    pub dt: f64,
    pub off: u32,
}

impl Step {
    fn has(&self, flag: u32) -> bool {
        self.flags & flag != 0
    }
    /// The suspect car of a running car pursuit.
    fn suspect(&self) -> Option<Entity> {
        self.veh.filter(|_| self.has(PURSUIT) && !self.has(FOOT))
    }
    fn chase_unit(&self) -> bool {
        TASKS[self.task].starts_with("chase")
    }
}

pub fn parse(text: &str) -> Option<Step> {
    let mut it = text.split_ascii_whitespace();
    let name = it.next()?;
    let task = TASKS.iter().position(|t| *t == name)?;
    let phase = match it.next()? {
        "lights" => Phase::Lights,
        "cruise" => Phase::Cruise,
        "drive" => Phase::Drive,
        "scene" => Phase::Scene,
        _ => return None,
    };
    let car = handle(it.next()?)?;
    let ped = handle(it.next()?)?;
    let me = handle(it.next()?)?;
    // all zeros = none
    let mut opt = || {
        let hex = it.next()?;
        if hex.len() == 32 && hex.bytes().all(|b| b == b'0') { Some(None) } else { handle(hex).map(Some) }
    };
    let (mine, last, veh, driver) = (opt()?, opt()?, opt()?, opt()?);
    let flags = it.next()?.parse().ok()?;
    let mut num = || it.next()?.parse::<f64>().ok().filter(|v| v.is_finite() && *v >= 0.0);
    let (t, dt) = (num()?, num()?);
    let off = it.next()?.parse().ok()?;
    Some(Step { task, phase, car, ped, me, mine, last, veh, driver, flags, t, dt, off })
}

#[derive(Clone, Copy)]
struct Natives {
    coords: u64,
    forward: u64,
    speed: u64,
    set_speed: u64,
    handbrake: u64,
    freeze: u64,
    engine_runs: u64,
    engine_on: u64,
    muted: u64,
    lights: u64,
    keep_engine: u64,
    siren_on: u64,
    siren_audio: u64,
    halt: u64,
    set_coords: u64,
    set_heading: u64,
    wheels: u64,
    collision: u64,
    on_ground: Option<u64>,
    /// Lua calls it through a bare pcall: missing only costs the pattern.
    siren_state: Option<u64>,
    // the AI group natives: missing = that group is off
    drive_to: Option<u64>,
    chase: Option<u64>,
    ram: Option<u64>,
    ability: Option<u64>,
    aggressive: Option<u64>,
}

#[derive(Default)]
struct Unit {
    car: Entity,
    phase: Option<Phase>,
    /// We reported a change from this phase: ignore its steps until Luau has applied it.
    done: Option<Phase>,
    task_t: f64,
    relit: bool,
    lit_t: f64,
    lit_k: u32,
    keep_t: f64,
    second: bool,
    quiet: Option<bool>,
    hunting: Option<bool>,
    near: Option<bool>,
    push_t: f64,
    skilled: bool,
}

impl Unit {
    fn relight(&mut self) {
        (self.relit, self.lit_t, self.lit_k) = (false, 0.0, 0);
    }
}

/// Fire and forget, like Lua's `call`.
fn run(host: &Host, hash: u64, args: &[u64]) -> [u64; 4] {
    invoke(host, hash, args).unwrap_or_default()
}

fn yes(host: &Host, hash: u64, args: &[u64]) -> bool {
    run(host, hash, args)[0] & 0xFF != 0
}

fn float(slot: u64) -> f32 {
    f32::from_bits(slot as u32)
}

fn f(v: f32) -> u64 {
    u64::from(v.to_bits())
}

/// The host functions one step needs; `off` collects the AI groups that are switched off.
struct Ctx<'a> {
    host: &'a Host,
    n: &'a Natives,
    off: &'a mut u32,
}

impl Ctx<'_> {
    fn xyz(&self, hash: u64, args: &[u64]) -> Option<[f32; 3]> {
        invoke(self.host, hash, args).map(|r| [float(r[0]), float(r[0] >> 32), float(r[1])])
    }
    fn pos(&self, e: Entity) -> Option<[f32; 3]> {
        self.xyz(self.n.coords, &[e[0], e[1], 1])
    }
    fn forward(&self, e: Entity) -> Option<[f32; 3]> {
        self.xyz(self.n.forward, &[e[0], e[1]])
    }
    fn speed(&self, e: Entity) -> f32 {
        float(run(self.host, self.n.speed, &[e[0], e[1]])[0])
    }
    /// Infinity when a position cannot be read, as dist_between does.
    fn distance(&self, a: Entity, b: Entity) -> f32 {
        let (Some(a), Some(b)) = (self.pos(a), self.pos(b)) else { return f32::INFINITY };
        ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2) + (a[2] - b[2]).powi(2)).sqrt()
    }
    fn log(&self, msg: &str) {
        log(self.host, &format!("leonida_rs: backup: {msg}"));
    }
    /// V.ai: the first error switches the group off for the session, here and in Luau.
    fn ai(&mut self, group: usize, hash: Option<u64>, args: &[u64]) -> bool {
        if *self.off & (1 << group) != 0 {
            return false;
        }
        let ok = hash.is_some_and(|h| invoke(self.host, h, args).is_some());
        if !ok {
            *self.off |= 1 << group;
            self.log(&format!("driving ai '{}' off for this session", GROUPS[group]));
            send(self.host, "lp.rs.backup.off", &format!("\"{}\"", GROUPS[group]));
        }
        ok
    }
    /// V.engine_start: a spawned car's engine is off, the bar stays dark.
    fn engine_start(&self, car: Entity) {
        if !yes(self.host, self.n.engine_runs, &car) {
            run(self.host, self.n.engine_on, &[car[0], car[1], 1, 1, 0]);
        }
    }
    fn mute(&self, car: Entity, on: bool) {
        run(self.host, self.n.muted, &[car[0], car[1], u64::from(on)]);
    }
    fn special_lights(&self, car: Entity, on: bool) {
        run(self.host, self.n.lights, &[car[0], car[1], u64::from(on)]);
    }
    fn siren_state(&self, car: Entity, state: u64) {
        if let Some(h) = self.n.siren_state {
            run(self.host, h, &[car[0], car[1], state, 0, 0]);
        }
    }
    fn lights_on(&self, car: Entity) {
        self.engine_start(car);
        self.mute(car, false);
        self.special_lights(car, true); // siren on, the VISE name is wrong
        run(self.host, self.n.keep_engine, &[car[0], car[1], 1]);
    }
    fn park(&self, u: &mut Unit, car: Entity) {
        run(self.host, self.n.set_speed, &[car[0], car[1], f(0.0), 0]);
        run(self.host, self.n.handbrake, &[car[0], car[1], 1]);
        run(self.host, self.n.freeze, &[car[0], car[1], 1]);
        // lights and mute are set again for the parked car
        u.quiet = None;
        u.relight();
        u.keep_t = 0.0;
        self.lights_on(car);
    }
    fn drive_to(&mut self, s: &Step, to: [f32; 3], fast: bool, speed: f32) {
        let v = vec3(to);
        let args = [
            s.ped[0], s.ped[1], s.car[0], s.car[1], v[0], v[1], f(speed), 1, 0,
            if fast { STYLE_RUSHED } else { STYLE_NORMAL }, f(6.0), f(12.0),
        ];
        self.ai(PULL, self.n.drive_to, &args);
    }
    fn mine_of(&self, s: &Step, car: Entity) -> Option<Entity> {
        s.mine.or(s.last).filter(|&m| m != car)
    }
    /// Behind the player's car with its heading, a bit into the lane; the stopped car often stands
    /// crooked on the kerb, so it is only the reference when the player's car is not there.
    fn lane_spot(&self, s: &Step, car: Entity) -> Option<([f32; 3], f32)> {
        let p = self.pos(car)?;
        let dir = self.forward(car)?;
        let mut back = LANE_BEHIND_M;
        if let Some(m) = self.mine_of(s, car).and_then(|m| self.pos(m)) {
            let (dx, dy) = (m[0] - p[0], m[1] - p[1]);
            let behind = -(dx * dir[0] + dy * dir[1]);
            let near = behind > 0.0 && behind < 30.0 && (dx * dir[1] - dy * dir[0]).abs() < 8.0;
            let d = self.forward(self.mine_of(s, car)?)?;
            if near && d[0] * dir[0] + d[1] * dir[1] > 0.5 {
                // (d[1], -d[0]) is right of the player's car; shift away from the stopped car, left if in line
                let side = if dy * d[0] - dx * d[1] < -1.5 { 1.0 } else { -1.0 };
                let spot = [
                    m[0] - d[0] * LANE_BEHIND_MINE_M + side * d[1] * LANE_SHIFT_M,
                    m[1] - d[1] * LANE_BEHIND_MINE_M - side * d[0] * LANE_SHIFT_M,
                    m[2],
                ];
                return Some((spot, (-d[0]).atan2(d[1]).to_degrees()));
            }
            if near {
                back = back.max(behind + LANE_BEHIND_MINE_M);
            }
        }
        let spot = [p[0] - dir[0] * back, p[1] - dir[1] * back, p[2]];
        Some((spot, (-dir[0]).atan2(dir[1]).to_degrees()))
    }
}

/// Lights and siren in the order that works on the player's own car: pattern off, off, on, pattern.
/// Later the bar is checked, the drive tasks may switch it off again.
fn relight(c: &Ctx, u: &mut Unit, s: &Step) {
    if !u.relit {
        u.lit_t += s.dt;
        let k = u.lit_k.max(1);
        if u.lit_t < 0.7 + 0.3 * f64::from(k) {
            return;
        }
        u.lit_k = k + 1;
        match k {
            1 => c.siren_state(s.car, 0),
            2 => c.special_lights(s.car, false),
            3 => {
                c.engine_start(s.car);
                c.mute(s.car, s.phase == Phase::Scene);
                c.special_lights(s.car, true);
            }
            _ => {
                c.siren_state(s.car, 1);
                (u.relit, u.lit_k, u.keep_t) = (true, 0, 0.0);
                c.log(&format!(
                    "{} lights set ({}), car says lights={} sound={}",
                    TASKS[s.task],
                    if s.has(RECRUITED) { "area car" } else { "spawned car" },
                    yes(c.host, c.n.siren_on, &s.car),
                    yes(c.host, c.n.siren_audio, &s.car),
                ));
            }
        }
    } else if s.phase == Phase::Drive {
        u.keep_t += s.dt;
        if u.keep_t >= 4.0 && !u.second {
            u.second = true; // once more: the game fits parts through a queue
            u.relight();
        } else if u.keep_t >= 4.0 {
            u.keep_t = 0.0;
            if invoke(c.host, c.n.siren_on, &s.car).is_some_and(|r| r[0] & 0xFF == 0) {
                c.log(&format!("{} lights went off, switching them on again", TASKS[s.task]));
                u.relight();
            } else {
                c.mute(s.car, false);
                c.siren_state(s.car, 1);
            }
        }
    }
}

/// Far behind, unlit, like a normal patrol until it is close to the suspect or passed by them.
fn cruise(c: &mut Ctx, u: &mut Unit, s: &Step) -> Option<&'static str> {
    let target = s.suspect().unwrap_or(s.me);
    let chasing = target != s.me;
    let at = c.pos(target);
    let here = c.pos(s.car);
    let (mut fx, mut fy, mut passed) = (0.0, 0.0, false);
    if s.has(RING)
        && chasing
        && let (Some(t), Some(h), Some(v)) = (at, here, c.forward(target))
    {
        (fx, fy) = (v[0], v[1]);
        passed = (h[0] - t[0]) * fx + (h[1] - t[1]) * fy < -RING_PASSED_M;
    }
    // a unit set ahead waits to be passed: by distance it joined after 2 s, hardly having driven
    let ahead = s.has(RING) && s.has(AHEAD) && chasing;
    let limit = if s.has(RING) { RING_MAX_S } else { CRUISE_MAX_S };
    if passed || s.t >= limit || (!ahead && c.distance(target, s.car) < CRUISE_M) {
        c.log(&format!("{} unit joining the pursuit after {:.0} s, {:.0} m", TASKS[s.task], s.t, c.distance(target, s.car)));
        return Some("lights");
    }
    if let Some(h) = here {
        run(c.host, c.n.collision, &vec3(h));
    }
    u.task_t += s.dt;
    if u.task_t >= 3.0 {
        u.task_t = 0.0;
        if let Some(mut to) = at {
            if s.has(AHEAD) && s.has(RING) {
                (to[0], to[1]) = (to[0] + fx * 250.0, to[1] + fy * 250.0); // drive their way, nobody turns round
            }
            c.drive_to(s, to, false, if ahead { RING_SPEED } else { 20.0 });
        }
    }
    None
}

fn lane(c: &mut Ctx, u: &mut Unit, s: &Step) -> Option<&'static str> {
    let (spot, heading) = c.lane_spot(s, s.veh?)?;
    let here = c.pos(s.car)?;
    let late = s.t > LANE_MAX_DRIVE_S;
    if (here[0] - spot[0]).powi(2) + (here[1] - spot[1]).powi(2) <= LANE_ARRIVE_M.powi(2) || late {
        let car = s.car;
        let off = ((here[0] - spot[0]).powi(2) + (here[1] - spot[1]).powi(2)).sqrt();
        let speed = c.speed(car);
        run(c.host, c.n.halt, &[car[0], car[1], f(2.0), 2, 0, 0]);
        let v = vec3(spot);
        run(c.host, c.n.set_coords, &[car[0], car[1], v[0], v[1], 0, 0, 0, f(0.0)]);
        run(c.host, c.n.set_heading, &[car[0], car[1], f(heading)]);
        // the spot's z is the other car's
        let ground = c.n.on_ground.map(|ground| yes(c.host, ground, &[car[0], car[1], 0, 0, 0]));
        let set = c.forward(car).map(|d| (-d[0]).atan2(d[1]).to_degrees());
        c.log(&format!("lane place: {off:.0} m off at {speed:.1} m/s, ground {ground:?}, heading {heading:.0} car {set:.0?}"));
        c.park(u, car);
        c.log(&format!("lane secured after {:.0} s{}", s.t, if late { " (placed there)" } else { "" }));
        return Some("scene");
    }
    u.task_t += s.dt;
    // a car that still stands did not take the order: give it again sooner
    if u.task_t >= 5.0 || (u.task_t >= 2.0 && c.speed(s.car) < 0.5) {
        u.task_t = 0.0;
        let far = c.distance(s.me, s.car) > 60.0;
        c.drive_to(s, spot, far, if far { 30.0 } else { 20.0 });
        let off = ((here[0] - spot[0]).powi(2) + (here[1] - spot[1]).powi(2)).sqrt();
        c.log(&format!("lane: {off:.0} m to go at {:.1} m/s after {:.0} s", c.speed(s.car), s.t));
    }
    None
}

fn drive(c: &mut Ctx, u: &mut Unit, s: &Step) -> Option<&'static str> {
    let suspect = s.suspect();
    let chase = s.has(PURSUIT) && !s.has(FOOT);
    let target = suspect.unwrap_or(s.me);
    let td = c.distance(target, s.car);
    if !chase && td <= ARRIVE_M {
        run(c.host, c.n.halt, &[s.car[0], s.car[1], f(8.0), 5, 0, 0]);
        c.park(u, s.car);
        c.log(&format!("on scene after {td:.0} m drive"));
        return Some("scene");
    }
    let hunt = s.driver.filter(|_| chase && s.chase_unit() && *c.off & (1 << CHASE) == 0);
    let near = hunt.is_some() && td < RAM_M;
    if u.hunting != Some(hunt.is_some()) || u.near != Some(near) {
        u.near = Some(near);
        u.task_t = 99.0; // switch at once (the chase task would go on into a stopped car)
    }
    u.hunting = Some(hunt.is_some());
    // the game's drivers are too slow: a small push twice a second while far behind, on all four wheels only
    u.push_t += s.dt;
    if let (Some(_), Some(veh)) = (hunt, suspect)
        && u.push_t >= 0.5
        && td > 100.0
    {
        u.push_t = 0.0;
        let v = c.speed(s.car);
        if yes(c.host, c.n.wheels, &s.car) && v > 5.0 && v < (c.speed(veh) + 8.0).min(BOOST_M_S) {
            run(c.host, c.n.set_speed, &[s.car[0], s.car[1], f(v + 3.0), 0]);
        }
    }
    u.task_t += s.dt;
    if u.task_t < if chase { 4.0 } else { 5.0 } {
        return None;
    }
    u.task_t = 0.0;
    if let Some(driver) = hunt {
        let (ped, car) = (s.ped, s.car);
        // the flee task's native with mission 2 (ram): the unit's goal is to stop the suspect, not to follow
        let rams = suspect.is_some_and(|veh| c.distance(veh, car) < RAM_M)
            && c.ai(RAM, c.n.ram, &[
                ped[0], ped[1], car[0], car[1], driver[0], driver[1], 2, f(RAM_SPEED), STYLE_RUSHED, f(-1.0), f(-1.0), 1,
            ]);
        if rams || c.ai(CHASE, c.n.chase, &[ped[0], ped[1], driver[0], driver[1], 0]) {
            c.log("chase task given");
            if !u.skilled
                && c.ai(SKILL, c.n.ability, &[ped[0], ped[1], f(1.0)])
                && c.ai(SKILL, c.n.aggressive, &[ped[0], ped[1], f(0.0)])
            {
                u.skilled = true;
                c.log("driver skill set");
                u.relight(); // the chase task had just been given: lights again
            }
        }
    } else if let Some(to) = c.pos(target) {
        let fast = chase || c.distance(s.me, s.car) > 60.0;
        c.drive_to(s, to, fast, if chase { 40.0 } else if fast { 30.0 } else { 20.0 });
    }
    None
}

/// One step of one unit. Returns the phase the unit goes to, if it changes.
// shortcut: Luau checked the handles one frame ago; one deleted in between is not caught (as with
// teleport). Luau sends "drop" before it releases a unit, so only the game itself could do that.
fn step(c: &mut Ctx, u: &mut Unit, s: &Step) -> Option<&'static str> {
    if u.phase != Some(s.phase) || s.has(RETASK) {
        u.phase = Some(s.phase);
        u.task_t = 99.0;
    }
    match s.phase {
        Phase::Lights => {
            c.lights_on(s.car); // a frame after the seat change
            if s.chase_unit() && c.speed(s.car) < 3.0 && !s.has(RING) && !s.has(RECRUITED) {
                let v = c.speed(s.mine.unwrap_or(s.me));
                run(c.host, c.n.set_speed, &[s.car[0], s.car[1], f((v * 0.8).min(35.0)), 0]);
            }
            Some("drive")
        }
        Phase::Cruise => cruise(c, u, s),
        Phase::Drive | Phase::Scene => {
            relight(c, u, s);
            let quiet = s.phase == Phase::Scene;
            if u.quiet != Some(quiet) {
                u.quiet = Some(quiet);
                c.mute(s.car, quiet);
            }
            if TASKS[s.task] == "lane" {
                if quiet { None } else { lane(c, u, s) }
            } else if !quiet {
                drive(c, u, s)
            } else if s.has(REJOIN) && s.suspect().is_some() {
                run(c.host, c.n.freeze, &[s.car[0], s.car[1], 0]);
                run(c.host, c.n.handbrake, &[s.car[0], s.car[1], 0]);
                Some("drive")
            } else {
                None
            }
        }
    }
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    wanted: [Option<Step>; TASKS.len()],
    units: [Unit; TASKS.len()],
    off: u32,
    answered: bool,
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "backup"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.backup.step", "lp.rs.backup.drop", "lp.rs.backup.reset"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        let need = |name| resolve(host, name);
        let want = |name| resolve(host, name).ok();
        self.natives = Some(Natives {
            coords: need("ENTITY::GET_ENTITY_COORDS")?,
            forward: need("ENTITY::GET_ENTITY_FORWARD_VECTOR")?,
            speed: need("ENTITY::GET_ENTITY_SPEED")?,
            set_speed: need("VEHICLE::SET_VEHICLE_FORWARD_SPEED")?,
            handbrake: need("VEHICLE::SET_VEHICLE_HANDBRAKE")?,
            freeze: need("ENTITY::FREEZE_ENTITY_POSITION")?,
            engine_runs: need("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING")?,
            engine_on: need("VEHICLE::SET_VEHICLE_ENGINE_ON")?,
            muted: need("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS")?,
            lights: need("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS")?,
            keep_engine: need("VEHICLE::SET_VEHICLE_KEEP_ENGINE_ON_WHEN_ABANDONED")?,
            siren_on: need("VEHICLE::IS_VEHICLE_SIREN_ON")?,
            siren_audio: need("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON")?,
            halt: need("VEHICLE::BRING_VEHICLE_TO_HALT")?,
            set_coords: need("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")?,
            set_heading: need("ENTITY::SET_ENTITY_HEADING")?,
            wheels: need("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS")?,
            collision: need("STREAMING::REQUEST_COLLISION_AT_COORD")?,
            siren_state: want("VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE"),
            on_ground: want("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY"),
            drive_to: want("TASK::TASK_VEHICLE_DRIVE_TO_COORD"),
            chase: want("TASK::TASK_VEHICLE_CHASE"),
            ram: want("TASK::TASK_VEHICLE_MISSION_PED_TARGET"),
            ability: want("PED::SET_DRIVER_ABILITY"),
            aggressive: want("PED::SET_DRIVER_AGGRESSIVENESS"),
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        match name {
            // script reload: forget everything, no native (the handles may be gone)
            "lp.rs.backup.reset" => {
                self.wanted = Default::default();
                self.units = Default::default();
                self.off = 0; // Luau's V.ai_off starts empty after a reload too
                self.answered = false;
            }
            "lp.rs.backup.drop" => {
                if let Some(i) = TASKS.iter().position(|t| *t == text) {
                    self.wanted[i] = None;
                    self.units[i] = Unit::default();
                }
            }
            _ => match parse(text) {
                Some(mut s) => {
                    if let Some(old) = self.wanted[s.task] {
                        s.dt += old.dt; // two steps before a tick: no time is lost
                        s.flags |= old.flags & RETASK;
                    }
                    self.wanted[s.task] = Some(s);
                }
                None => log(host, "leonida_rs: backup: bad step ignored"),
            },
        }
    }

    fn tick(&mut self, host: &Host, _dt: f64) {
        let Some(natives) = self.natives else { return };
        for i in 0..TASKS.len() {
            let Some(s) = self.wanted[i].take() else { continue };
            let u = &mut self.units[i];
            if u.car != s.car {
                *u = Unit { car: s.car, ..Unit::default() };
            }
            if u.done == Some(s.phase) {
                continue;
            }
            u.done = None;
            if !self.answered {
                self.answered = true;
                log(host, "leonida_rs: backup: the plugin is driving the unit");
            }
            self.off |= s.off;
            let mut c = Ctx { host, n: &natives, off: &mut self.off };
            if let Some(next) = step(&mut c, u, &s) {
                u.done = Some(s.phase);
                // Luau matches the unit by the same hex it sent
                let hex = format!("{:016x}{:016x}", s.car[0].swap_bytes(), s.car[1].swap_bytes());
                send(host, "lp.rs.backup.report", &format!("\"{hex} {next}\""));
            }
        }
    }
}
