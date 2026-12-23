//! The F4 teleport: jump, hold still while the ground loads, let go.
//! Same natives and signatures as lib/leonida_responder/technique/teleport.luau.
use crate::common::*;
use crate::ffi::Host;

#[derive(Clone, Copy)]
pub struct Natives {
    collision: u64,
    coords: u64,
    freeze: u64,
    exists: u64,
}

pub struct Job {
    pub ent: Entity,
    pub pos: [f32; 3],
    pub left_s: f64,
}

impl Natives {
    /// Err names the native the host could not resolve.
    pub fn resolve(host: &Host) -> Result<Natives, &'static str> {
        Ok(Natives {
            collision: resolve(host, "STREAMING::REQUEST_COLLISION_AT_COORD")?,
            coords: resolve(host, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET")?,
            freeze: resolve(host, "ENTITY::FREEZE_ENTITY_POSITION")?,
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
        })
    }
}

/// "<32 hex handle> <x> <y> <z> <freeze ms>", written by the Luau side.
pub fn parse(text: &str) -> Option<Job> {
    let mut it = text.split_ascii_whitespace();
    let ent = handle(it.next()?)?;
    let mut num = || it.next()?.parse::<f32>().ok().filter(|v| v.is_finite());
    let pos = [num()?, num()?, num()?];
    let left_s = (f64::from(num()?) / 1000.0).clamp(0.0, 10.0);
    Some(Job { ent, pos, left_s })
}

// shortcut: a handle deleted in the same frame as this check is not caught (the Luau side cancels
// on its next tick); if a jump ever faults, keep a list of deleted handles here.
fn exists(host: &Host, n: &Natives, ent: Entity) -> bool {
    invoke(host, n.exists, &ent).is_some_and(|r| r[0] & 0xFF != 0)
}

fn collision(host: &Host, n: &Natives, pos: [f32; 3]) {
    invoke(host, n.collision, &vec3(pos));
}

fn freeze(host: &Host, n: &Natives, ent: Entity, on: bool) {
    invoke(host, n.freeze, &[ent[0], ent[1], u64::from(on)]);
}

/// Script tick only. False when the jump did not happen.
pub fn start(host: &Host, n: &Natives, job: &Job) -> bool {
    if !exists(host, n, job.ent) {
        return false;
    }
    collision(host, n, job.pos);
    let p = vec3(job.pos);
    // handle, position, three false flags, heading 0.0
    if invoke(host, n.coords, &[job.ent[0], job.ent[1], p[0], p[1], 0, 0, 0, 0]).is_none() {
        return false;
    }
    freeze(host, n, job.ent, true);
    true
}

/// Script tick only. True when the job is finished.
pub fn step(host: &Host, n: &Natives, job: &mut Job, dt: f64) -> bool {
    job.left_s -= dt;
    let alive = exists(host, n, job.ent);
    if alive {
        collision(host, n, job.pos);
    }
    if job.left_s > 0.0 && alive {
        return false;
    }
    if alive {
        freeze(host, n, job.ent, false);
    }
    true
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    /// Set by the event, started on the next tick.
    wanted: Option<Job>,
    running: Option<Job>,
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "teleport"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.tp", "lp.rs.tp.cancel"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives::resolve(host)?);
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        if name == "lp.rs.tp.cancel" {
            // the entity is gone: no further native on it
            self.wanted = None;
            self.running = None;
        } else if let Some(job) = parse(text) {
            self.wanted = Some(job);
        } else {
            log(host, "leonida_rs: bad teleport request ignored");
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let Some(natives) = self.natives else { return };
        if let Some(job) = self.wanted.take() {
            if start(host, &natives, &job) {
                self.running = Some(job);
            } else {
                log(host, "leonida_rs: teleport failed");
            }
        } else if let Some(job) = self.running.as_mut() {
            if step(host, &natives, job, dt) {
                self.running = None;
                log(host, "leonida_rs: teleport done");
            }
        }
    }
}
