//! Fits police parts on a car, a few per tick. Lua plans the parts and checks the result.
//! Same natives and signatures as lib/leonida_responder/garage/shop.luau.
//!
//! lp.rs.shop.dress "<job> <car> <per tick> <op>...", op = a:ITEM (add), r:ITEM (remove),
//! f:SLOT:ITEM (exactly this item in the slot, `-` = nothing); hex numbers.
//! lp.rs.shop.done "<job>" follows the last op, also when the car is gone. lp.rs.shop.cancel "<job>".
use crate::common::*;
use crate::ffi::Host;
use std::collections::VecDeque;

#[derive(Clone, Copy)]
struct Natives {
    exists: u64,
    add: u64,
    remove: u64,
    current: u64,
}

#[derive(Debug, PartialEq)]
pub enum Op {
    Add(u32),
    Remove(u32),
    Fit(u32, Option<u32>),
}

pub struct Job {
    pub id: u32,
    pub car: Entity,
    pub per_tick: usize,
    pub ops: VecDeque<Op>,
    total: usize,
    ticks: u32,
    secs: f64,
}

fn op(text: &str) -> Option<Op> {
    let hex = |s: &str| u32::from_str_radix(s, 16).ok();
    let (kind, rest) = text.split_once(':')?;
    match kind {
        "a" => Some(Op::Add(hex(rest)?)),
        "r" => Some(Op::Remove(hex(rest)?)),
        "f" => {
            let (slot, item) = rest.split_once(':')?;
            Some(Op::Fit(hex(slot)?, if item == "-" { None } else { Some(hex(item)?) }))
        }
        _ => None,
    }
}

/// None when any part of the request is wrong: a half-read list must not end up on a car.
pub fn parse(text: &str) -> Option<Job> {
    let mut it = text.split_ascii_whitespace();
    let id = it.next()?.parse().ok()?;
    let car = handle(it.next()?)?;
    let per_tick = it.next()?.parse::<usize>().ok().filter(|n| (1..=10).contains(n))?;
    let ops = it.map(op).collect::<Option<VecDeque<_>>>()?;
    Some(Job { id, car, per_tick, total: ops.len(), ops, ticks: 0, secs: 0.0 })
}

fn apply(host: &Host, n: &Natives, car: Entity, op: &Op) {
    let add = |item: u32| invoke(host, n.add, &[car[0], car[1], u64::from(item), 0]);
    let remove = |item: u32| invoke(host, n.remove, &[car[0], car[1], u64::from(item)]);
    match *op {
        Op::Add(item) => {
            add(item);
        }
        Op::Remove(item) => {
            remove(item);
        }
        Op::Fit(slot, want) => {
            let now = invoke(host, n.current, &[car[0], car[1], u64::from(slot)])
                .map(|r| r[0] as u32)
                .filter(|&item| item != 0 && item != u32::MAX);
            if now != want {
                if let Some(item) = now {
                    remove(item);
                }
                if let Some(item) = want {
                    add(item);
                }
            }
        }
    }
}

#[derive(Default)]
pub struct State {
    natives: Option<Natives>,
    jobs: Vec<Job>,
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "shop"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.shop.dress", "lp.rs.shop.cancel", "lp.rs.shop.reset"]
    }

    fn resolve(&mut self, host: &Host) -> Result<(), &'static str> {
        self.natives = Some(Natives {
            exists: resolve(host, "ENTITY::DOES_ENTITY_EXIST")?,
            add: resolve(host, "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE")?,
            remove: resolve(host, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE")?,
            current: resolve(host, "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE")?,
        });
        Ok(())
    }

    fn event(&mut self, host: &Host, name: &str, text: &str) {
        match name {
            "lp.rs.shop.reset" => self.jobs.clear(),
            "lp.rs.shop.cancel" => {
                if let Ok(id) = text.parse::<u32>() {
                    self.jobs.retain(|j| j.id != id);
                }
            }
            _ => match parse(text) {
                Some(job) => {
                    // a new job for the same car replaces the old one
                    self.jobs.retain(|j| j.car != job.car);
                    self.jobs.push(job);
                }
                None => log(host, "leonida_rs: bad shop request ignored"),
            },
        }
    }

    fn tick(&mut self, host: &Host, dt: f64) {
        let Some(n) = self.natives else { return };
        self.jobs.retain_mut(|job| {
            job.ticks += 1;
            job.secs += dt;
            let alive = invoke(host, n.exists, &job.car).is_some_and(|r| r[0] & 0xFF != 0);
            if alive {
                for _ in 0..job.per_tick {
                    let Some(op) = job.ops.pop_front() else { break };
                    apply(host, &n, job.car, &op);
                }
                if !job.ops.is_empty() {
                    return true;
                }
            }
            log(
                host,
                &format!(
                    "leonida_rs: shop: {} of {} parts in {} ticks, {:.1} s{}",
                    job.total - job.ops.len(),
                    job.total,
                    job.ticks,
                    job.secs,
                    if alive { "" } else { " (car gone)" }
                ),
            );
            send(host, "lp.rs.shop.done", &format!("\"{}\"", job.id));
            false
        });
    }
}
