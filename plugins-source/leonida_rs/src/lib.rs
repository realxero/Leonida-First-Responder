//! Leonida Patrol's Rust plugin. The Luau mod sends commands over the VISE event bus. It has no
//! Luau copy of these features any more: without this plugin they are off.
//!
//! lp.rs.ping -> lp.rs.pong "<names of the ready modules>". Every other event belongs to a module.
pub mod common;
pub mod ffi;
use common::{log, send};
use ffi::*;
use std::ffi::c_void;
use std::sync::{Mutex, MutexGuard};

/// One file per module, each with a `pub struct State: Default + Module`.
pub trait Module: Send {
    /// What the Luau side looks for in lp.rs.pong.
    fn name(&self) -> &'static str;
    fn events(&self) -> &'static [&'static str];
    /// Looks up the natives, on each ping until it succeeds. Err names the missing one.
    fn resolve(&mut self, host: &Host) -> Result<(), &'static str>;
    /// One of `events()`, payload without its JSON quotes. No natives here: remember the order.
    fn event(&mut self, host: &Host, name: &str, text: &str);
    /// Natives are allowed here. Only runs once resolved.
    fn tick(&mut self, host: &Host, dt: f64);
}

macro_rules! modules {
    ($($name:ident,)*) => {
        $(pub mod $name;)*
        fn all_modules() -> Vec<Slot> {
            vec![$(Slot { module: Box::new($name::State::default()), ready: false, failed: false },)*]
        }
    };
}
// one line per module
modules! {
    backup,
    gate,
    group,
    locker,
    shop,
    teleport,
    voice,
    r#yield,
}

struct Slot {
    module: Box<dyn Module>,
    ready: bool,
    /// The missing native was logged.
    failed: bool,
}

struct Session {
    host: &'static Host,
    tick: Handle,
    events: Vec<Handle>,
    modules: Vec<Slot>,
}
// The host table and its ctx are valid from init to shutdown and usable from the host's threads.
unsafe impl Send for Session {}
static SESSION: Mutex<Option<Session>> = Mutex::new(None);

fn session() -> MutexGuard<'static, Option<Session>> {
    SESSION.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

unsafe fn text<'a>(s: Str) -> &'a str {
    if s.len == 0 {
        return "";
    }
    std::str::from_utf8(unsafe { std::slice::from_raw_parts(s.data, s.len) }).unwrap_or("")
}

#[link(name = "user32")]
unsafe extern "system" {
    fn EnumWindows(each: unsafe extern "system" fn(*mut c_void, isize) -> i32, out: isize) -> i32;
    fn GetWindowThreadProcessId(window: *mut c_void, process: *mut u32) -> u32;
    fn IsWindowVisible(window: *mut c_void) -> i32;
    fn GetClientRect(window: *mut c_void, rect: *mut [i32; 4]) -> i32;
}

unsafe extern "system" fn largest(window: *mut c_void, out: isize) -> i32 {
    let (mut pid, mut rect) = (0u32, [0i32; 4]);
    unsafe {
        GetWindowThreadProcessId(window, &mut pid);
        if pid == std::process::id() && IsWindowVisible(window) != 0 && GetClientRect(window, &mut rect) != 0 {
            let best = &mut *(out as *mut (i32, i32));
            if i64::from(rect[2]) * i64::from(rect[3]) > i64::from(best.0) * i64::from(best.1) {
                *best = (rect[2], rect[3]);
            }
        }
    }
    1
}

/// Client size of the game's biggest window.
fn window_size() -> Option<(i32, i32)> {
    let mut best = (0i32, 0i32);
    unsafe { EnumWindows(largest, (&raw mut best) as isize) };
    (best.0 >= 320 && best.1 >= 200).then_some(best)
}

unsafe extern "C" fn on_tick(_user: *mut c_void, dt: f64) {
    let mut guard = session();
    let Some(s) = guard.as_mut() else { return };
    for slot in s.modules.iter_mut().filter(|slot| slot.ready) {
        slot.module.tick(s.host, dt);
    }
}

unsafe extern "C" fn on_event(_user: *mut c_void, name: Str, payload: Str) {
    let (name, payload) = unsafe { (text(name), text(payload)) };
    let mut guard = session();
    let Some(s) = guard.as_mut() else { return };
    if name == "lp.rs.ping" {
        for slot in s.modules.iter_mut().filter(|slot| !slot.ready) {
            match slot.module.resolve(s.host) {
                Ok(()) => slot.ready = true,
                Err(native) if !slot.failed => {
                    slot.failed = true;
                    log(s.host, &format!("leonida_rs: native not found: {native}"));
                }
                Err(_) => {}
            }
        }
        let ready: Vec<&str> = s.modules.iter().filter(|slot| slot.ready).map(|slot| slot.module.name()).collect();
        send(s.host, "lp.rs.pong", &format!("\"{}\"", ready.join(" ")));
        // VISE 0.9 overlay reports 0x0, the game 3840x2160: the pictures need the window itself
        if let Some((w, h)) = window_size() {
            send(s.host, "lp.rs.screen", &format!("\"{w}x{h}\""));
        }
        return;
    }
    for slot in s.modules.iter_mut().filter(|slot| slot.ready && slot.module.events().contains(&name)) {
        // commands are JSON strings without escapes: strip the quotes
        slot.module.event(s.host, name, payload.trim_matches('"'));
    }
}

/// # Safety
/// Called by VISE with valid pointers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vise_plugin_init(host: *const Host, info: *mut PluginInfo) -> i32 {
    if host.is_null() || info.is_null() {
        return ERR_INVALID_ARG;
    }
    // Check size before touching the rest of the table.
    if (unsafe { (*host).size } as usize) < size_of::<Host>() {
        return ERR_ABI_MISMATCH;
    }
    let host: &'static Host = unsafe { &*host };
    if host.abi_major != ABI_MAJOR || host.abi_minor < ABI_MINOR_NEEDED {
        return ERR_ABI_MISMATCH;
    }
    let (Some(register_tick), Some(unregister_tick), Some(subscribe), Some(unsubscribe)) =
        (host.register_tick, host.unregister_tick, host.subscribe_event, host.unsubscribe_event)
    else {
        return ERR_INVALID_ARG;
    };

    let mut tick = Handle::default();
    let status = unsafe { register_tick(host.ctx, on_tick, std::ptr::null_mut(), &mut tick) };
    if status != OK {
        return status;
    }
    let mut events = Vec::new();
    let modules = all_modules();
    for name in std::iter::once("lp.rs.ping").chain(modules.iter().flat_map(|slot| slot.module.events().iter().copied())) {
        let mut handle = Handle::default();
        let status = unsafe { subscribe(host.ctx, Str::new(name), on_event, std::ptr::null_mut(), &mut handle) };
        if status != OK {
            unsafe {
                unregister_tick(host.ctx, tick);
                for h in events {
                    unsubscribe(host.ctx, h);
                }
            }
            return status;
        }
        events.push(handle);
    }

    unsafe {
        info.write(PluginInfo {
            size: size_of::<PluginInfo>() as u32,
            abi_major: ABI_MAJOR,
            abi_minor: ABI_MINOR_NEEDED,
            name: Str::new("leonida_rs"),
            version: Str::new(env!("CARGO_PKG_VERSION")),
            author: Str::new("Leonida Patrol"),
        });
    }
    *session() = Some(Session { host, tick, events, modules });
    log(host, "leonida_rs: loaded");
    OK
}

/// # Safety
/// Called by VISE with the table passed to vise_plugin_init.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vise_plugin_shutdown(_host: *const Host) {
    let Some(s) = session().take() else { return };
    // natives are unavailable at shutdown: a running freeze cannot be undone here
    unsafe {
        if let Some(f) = s.host.unregister_tick {
            f(s.host.ctx, s.tick);
        }
        if let Some(f) = s.host.unsubscribe_event {
            for h in s.events {
                f(s.host.ctx, h);
            }
        }
    }
    log(s.host, "leonida_rs: shutdown");
}

#[cfg(test)]
mod tests {
    #[test]
    fn names_and_events_are_unique() {
        let mut seen = std::collections::HashSet::from(["lp.rs.ping", "lp.rs.pong"]);
        for slot in super::all_modules() {
            assert!(seen.insert(slot.module.name()), "{}", slot.module.name());
            for event in slot.module.events() {
                assert!(seen.insert(event), "{event}");
            }
        }
    }
}
