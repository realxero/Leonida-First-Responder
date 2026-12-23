//! Traffic makes room for the light bar and halts at a traffic stop.
//! Same rules, natives and signatures as lib/leonida_responder/gyrophares/yield.luau.
//!
//! Luau finds the cars and decides which ones may get orders (only it knows our own and deleted handles),
//! this module decides which car gets which order. A native runs only on handles of the latest message:
//!   lp.rs.yield.step    "<now s> <step s> <lights|stop|-> <me> <src|-> <veh>:<drv|-> ..."
//!   lp.rs.yield.release "<why>|<veh>:<drv|-> ..."
//!   lp.rs.yield.reset   forget everything, no natives
//! and the module answers lp.rs.yield.state "<held veh> ..." after each step or release.
use crate::common::*;
use crate::ffi::Host;
use std::collections::HashMap;

const RANGE_M: f32 = 100.0;
const MIN_M: f32 = 7.0;
const MAX_CARS: usize = 6;
const AHEAD_DOT: f32 = 0.55;
const SAME_WAY_DOT: f32 = 0.2;
const SIDE_M: f32 = 4.0;
const LANE_M: f32 = 1.5;
const STOPPED_M: f32 = 5.0;
const MAX_S: f64 = 20.0;
const AGAIN_S: f64 = 15.0;
const STOP_RADIUS_M: f32 = 70.0;
const HALT_S: i32 = 4;
const STYLE_NORMAL: u32 = 786603;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode {
    Lights,
    Stop,
}

pub struct Car {
    pub veh: Entity,
    hex: String,
    pub drv: Option<Entity>,
}

pub struct Step {
    pub now: f64,
    pub step: f64,
    pub me: Entity,
    /// The patrol car the traffic reacts to.
    pub src: Option<(Entity, Mode)>,
    pub cars: Vec<Car>,
}

enum Order {
    Step(Step),
    Release(String, Vec<Car>),
    Reset,
}

fn car(text: &str) -> Option<Car> {
    let (veh, drv) = text.split_once(':')?;
    let drv = if drv == "-" { None } else { Some(handle(drv)?) };
    Some(Car { veh: handle(veh)?, hex: veh.to_string(), drv })
}

pub fn parse_step(text: &str) -> Option<Step> {
    let mut it = text.split_ascii_whitespace();
    let mut num = || it.next()?.parse::<f64>().ok().filter(|v| v.is_finite() && *v >= 0.0);
    let (now, step) = (num()?, num()?);
    let mode = it.next()?;
    let me = handle(it.next()?)?;
    let src = it.next()?;
    let src = match mode {
        "-" => None,
        "lights" => Some((handle(src)?, Mode::Lights)),
        "stop" => Some((handle(src)?, Mode::Stop)),
        _ => return None,
    };
    let cars = it.map(car).collect::<Option<Vec<_>>>()?;
    Some(Step { now, step, me, src, cars })
}

fn parse_release(text: &str) -> Option<Order> {
    let (why, cars) = text.split_once('|')?;
    let cars = cars.split_ascii_whitespace().map(car).collect::<Option<Vec<_>>>()?;
    Some(Order::Release(why.to_string(), cars))
}

#[derive(Clone, Copy)]
struct Natives {
    coords: u64,
    forward: u64,
    speed: u64,
    drive_to: u64,
    wander: u64,
    halt: u64,
}

struct Held {
    drv: Entity,
    t: f64,
    mode: Mode,
    /// The spot at the side (lights only).
    target: Option<(f32, f32)>,
    parked: bool,
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    queue: Vec<Order>,
    held: HashMap<Entity, Held>,
    cool: HashMap<Entity, f64>,
    due: HashMap<Entity, f64>,
    now: f64,
    seed: u32,
    seen_n: Option<usize>,
    /// A refused order native switches its group off for the session.
    drive_off: bool,
    halt_off: bool,
}

fn xyz(host: &Host, hash: u64, args: &[u64]) -> Option<[f32; 3]> {
    let r = invoke(host, hash, args)?;
    Some([f32::from_bits(r[0] as u32), f32::from_bits((r[0] >> 32) as u32), f32::from_bits(r[1] as u32)])
}

fn f(v: f32) -> u64 {
    u64::from(v.to_bits())
}

impl State {
    /// 0..1, only for the drivers' reaction time.
    fn random(&mut self) -> f64 {
        let mut x = self.seed.max(1);
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.seed = x;
        f64::from(x) / f64::from(u32::MAX)
    }

    fn coords(&self, host: &Host, n: &Natives, e: Entity) -> Option<[f32; 3]> {
        xyz(host, n.coords, &[e[0], e[1], 1])
    }

    fn forward(&self, host: &Host, n: &Natives, e: Entity) -> Option<[f32; 3]> {
        xyz(host, n.forward, &e)
    }

    fn halt(&mut self, host: &Host, n: &Natives, veh: Entity, seconds: i32) -> bool {
        if self.halt_off {
            return false;
        }
        let ok = invoke(host, n.halt, &[veh[0], veh[1], f(8.0), u64::from(seconds as u32), 0, 0]).is_some();
        if !ok {
            self.halt_off = true;
            log(host, "leonida_rs: yield: halt orders off for this session: VEHICLE::BRING_VEHICLE_TO_HALT");
        }
        ok
    }

    fn drive(&mut self, host: &Host, hash: u64, name: &str, args: &[u64]) -> bool {
        if self.drive_off {
            return false;
        }
        let ok = invoke(host, hash, args).is_some();
        if !ok {
            self.drive_off = true;
            log(host, &format!("leonida_rs: yield: driving orders off for this session: {name}"));
        }
        ok
    }

    /// Let a held car go on. `car` is from the current message.
    fn release(&mut self, host: &Host, n: &Natives, car: &Car, why: &str) {
        let Some(y) = self.held.remove(&car.veh) else { return };
        self.cool.insert(car.veh, self.now);
        if car.drv == Some(y.drv) {
            let args = [y.drv[0], y.drv[1], car.veh[0], car.veh[1], f(14.0), u64::from(STYLE_NORMAL), 0];
            self.drive(host, n.wander, "TASK::TASK_VEHICLE_DRIVE_WANDER", &args);
        }
        log(host, &format!("leonida_rs: yield: a car is let go ({why}, {:.0} s)", y.t));
    }

    /// Cars already yielding: time, and whether the patrol car has passed.
    fn update_held(&mut self, host: &Host, n: &Natives, s: &Step) {
        // not in the message: gone, dead or ours now. No native on it.
        self.held.retain(|veh, _| s.cars.iter().any(|c| c.veh == *veh));
        if self.held.is_empty() {
            return;
        }
        let me = self.coords(host, n, s.me);
        for c in &s.cars {
            let Some(y) = self.held.get_mut(&c.veh) else { continue };
            y.t += s.step;
            let (t, mode, target, mut parked) = (y.t, y.mode, y.target, y.parked);
            let drop = if t > MAX_S {
                Some("time is up")
            } else if s.src.is_none() {
                Some("lights are off")
            } else if mode == Mode::Stop {
                self.halt(host, n, c.veh, HALT_S); // the halt runs out: again
                None
            } else if let (Some((src, Mode::Lights)), Some(m)) = (s.src, me) {
                let v = self.coords(host, n, c.veh);
                if let (Some((tx, ty)), Some(v)) = (target, v) {
                    let (ex, ey) = (v[0] - tx, v[1] - ty);
                    parked = parked || ex * ex + ey * ey < STOPPED_M * STOPPED_M;
                    if parked {
                        self.halt(host, n, c.veh, 1); // short halts, so it drives off soon after the release
                        if let Some(y) = self.held.get_mut(&c.veh) {
                            y.parked = true;
                        }
                    }
                }
                let fw = self.forward(host, n, src);
                match (v, fw) {
                    (Some(v), Some(fw)) if (v[0] - m[0]) * fw[0] + (v[1] - m[1]) * fw[1] < -12.0 => Some("the patrol car has passed"),
                    _ => None,
                }
            } else {
                None
            };
            if let Some(why) = drop {
                self.release(host, n, c, why);
            }
        }
    }

    fn step(&mut self, host: &Host, n: &Natives, s: &Step) {
        self.now = s.now;
        self.update_held(host, n, s);
        let Some((src, mode)) = s.src else {
            self.due.clear();
            return;
        };
        let (Some(sp), Some(sf)) = (self.coords(host, n, src), self.forward(host, n, src)) else { return };
        for c in &s.cars {
            if self.held.len() >= MAX_CARS || self.drive_off {
                break;
            }
            let Some(drv) = c.drv else { continue };
            if self.held.contains_key(&c.veh) || self.cool.get(&c.veh).is_some_and(|t| s.now - t <= AGAIN_S) {
                continue;
            }
            let speed = invoke(host, n.speed, &c.veh).map_or(0.0, |r| f32::from_bits(r[0] as u32));
            if speed.is_nan() || speed <= 1.0 {
                continue;
            }
            let Some(v) = self.coords(host, n, c.veh) else { continue };
            let (dx, dy) = (v[0] - sp[0], v[1] - sp[1]);
            let d = (dx * dx + dy * dy).sqrt();
            if !(MIN_M..=RANGE_M).contains(&d) {
                continue;
            }
            let Some(vf) = self.forward(host, n, c.veh) else { continue };
            let held = |mode, target| Held { drv, t: 0.0, mode, target, parked: false };
            if mode == Mode::Stop {
                // drives toward the stopped cars: halt it (the game lets it go on after the duration)
                if d <= STOP_RADIUS_M && (-dx * vf[0] - dy * vf[1]) / d >= AHEAD_DOT && self.halt(host, n, c.veh, HALT_S) {
                    self.held.insert(c.veh, held(mode, None));
                }
                continue;
            }
            let ahead = (dx * sf[0] + dy * sf[1]) / d;
            let same = vf[0] * sf[0] + vf[1] * sf[1];
            if ahead < AHEAD_DOT || same < SAME_WAY_DOT {
                continue;
            }
            // drivers notice us one after another: near ones first, each a bit differently
            match self.due.get(&c.veh).copied() {
                None => {
                    let at = s.now + 0.2 + f64::from(d) / 60.0 + self.random() * 0.6;
                    self.due.insert(c.veh, at);
                }
                Some(at) if s.now >= at => {
                    let step_m = (speed * 2.5).clamp(18.0, 45.0); // fast cars get more road to slow down
                    // cars left of the patrol car must not cross its path to the right
                    let lat = dx * sf[1] - dy * sf[0]; // > 0: right of the patrol car
                    let side = if lat < -LANE_M { -SIDE_M } else { SIDE_M };
                    let tx = v[0] + vf[0] * step_m + vf[1] * side;
                    let ty = v[1] + vf[1] * step_m - vf[0] * side;
                    let pos = vec3([tx, ty, v[2]]);
                    let args = [
                        drv[0], drv[1], c.veh[0], c.veh[1], pos[0], pos[1],
                        f((speed * 0.7).clamp(5.0, 14.0)), 1, 0, u64::from(STYLE_NORMAL), f(2.5), f(12.0),
                    ];
                    if self.drive(host, n.drive_to, "TASK::TASK_VEHICLE_DRIVE_TO_COORD", &args) {
                        self.due.remove(&c.veh);
                        self.held.insert(c.veh, held(mode, Some((tx, ty))));
                    }
                }
                Some(_) => {}
            }
        }
        if self.seen_n != Some(self.held.len()) {
            self.seen_n = Some(self.held.len());
            let how = if mode == Mode::Lights { "lights" } else { "stop" };
            log(host, &format!("leonida_rs: yield: {} car(s) make room ({how})", self.held.len()));
        }
    }

    fn answer(&self, host: &Host, cars: &[Car]) {
        let held: Vec<&str> = cars.iter().filter(|c| self.held.contains_key(&c.veh)).map(|c| c.hex.as_str()).collect();
        // a car picked in this step is in the message too, so `cars` covers every held one
        send(host, "lp.rs.yield.state", &format!("\"{}\"", held.join(" ")));
    }
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "yield"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.yield.step", "lp.rs.yield.release", "lp.rs.yield.reset"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            coords: resolve(host, "ENTITY::GET_ENTITY_COORDS")?,
            forward: resolve(host, "ENTITY::GET_ENTITY_FORWARD_VECTOR")?,
            speed: resolve(host, "ENTITY::GET_ENTITY_SPEED")?,
            drive_to: resolve(host, "TASK::TASK_VEHICLE_DRIVE_TO_COORD")?,
            wander: resolve(host, "TASK::TASK_VEHICLE_DRIVE_WANDER")?,
            halt: resolve(host, "VEHICLE::BRING_VEHICLE_TO_HALT")?,
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        let order = match name {
            "lp.rs.yield.step" => parse_step(text).map(Order::Step),
            "lp.rs.yield.release" => parse_release(text),
            // Luau reloaded. Queued like the others: the old script's release from on_unload must run first.
            _ => Some(Order::Reset),
        };
        match order {
            Some(order) => self.queue.push(order),
            None => log(host, "leonida_rs: bad yield request ignored"),
        }
    }

    // shortcut: a handle deleted between Luau's message and this tick is not caught (our own cars are
    // never in it); if an order ever faults, have Luau send an abort as the teleport does.
    fn tick(&mut self, host: &Host, _dt: f64) {
        let Some(n) = self.natives else { return };
        for order in std::mem::take(&mut self.queue) {
            match order {
                Order::Step(s) => {
                    self.step(host, &n, &s);
                    self.answer(host, &s.cars);
                }
                Order::Release(why, cars) => {
                    for c in &cars {
                        self.release(host, &n, c, &why);
                    }
                    self.held.clear();
                    self.due.clear();
                    self.answer(host, &cars);
                }
                Order::Reset => {
                    // whether these handles still live is unknown, so no natives
                    self.held.clear();
                    self.cool.clear();
                    self.due.clear();
                    self.seen_n = None;
                }
            }
        }
    }
}
