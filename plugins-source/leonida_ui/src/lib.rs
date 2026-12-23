//! leonida_ui.asi: our own renderer. A click-through window over the game,
//! composed by DirectComposition and drawn with Direct2D: no game hook, so frame generation does not matter.
//! Lua sends a draw list every tick (`lp.ui.frame`); silence for 500 ms hides the window (pause, reload).

#[allow(dead_code)]
#[path = "../../leonida_rs/src/ffi.rs"]
mod ffi;
mod photo;
mod render;
mod state;

use ffi::*;
use std::ffi::c_void;
use std::mem::size_of;
use std::sync::Mutex;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::Ordering::Relaxed;
use std::thread::JoinHandle;

struct Session {
    host: &'static Host,
    tick: Handle,
    events: Vec<Handle>,
    thread: Option<JoinHandle<()>>,
}
// VISE calls the plugin from its own threads; the table behind `host` lives as long as the process.
unsafe impl Send for Session {}
static SESSION: Mutex<Option<Session>> = Mutex::new(None);

fn log(host: &Host, message: &str) {
    if let Some(f) = host.log {
        unsafe { f(host.ctx, LOG_INFO, Str::new(message)) }
    }
}

unsafe fn text<'a>(s: Str) -> &'a str {
    if s.data.is_null() {
        return "";
    }
    std::str::from_utf8(unsafe { std::slice::from_raw_parts(s.data, s.len) }).unwrap_or("")
}

/// The render thread may not call VISE: its messages are logged from here.
unsafe extern "C" fn on_tick(_user: *mut c_void, _dt: f64) {
    let lines = std::mem::take(&mut *state::lock(&state::LOG));
    let guard = state::lock(&SESSION);
    let Some(s) = guard.as_ref() else { return };
    for line in lines {
        log(s.host, &line);
    }
    let done = std::mem::take(&mut *state::lock(&state::PHOTO_DONE));
    if let Some(f) = s.host.emit_event {
        for line in done {
            let payload = format!("\"{}\"", line.replace(['"', '\\'], " "));
            unsafe { f(s.host.ctx, Str::new("lp.ui.photo_done"), Str::new(&payload), EMIT_DEFERRED) };
        }
    }
    // a dead renderer must not leave the menu invisible: the script draws it again
    static GONE: AtomicBool = AtomicBool::new(false);
    if !state::ALIVE.load(Relaxed)
        && !GONE.swap(true, Relaxed)
        && let Some(f) = s.host.emit_event
    {
        unsafe { f(s.host.ctx, Str::new("lp.ui.gone"), Str::new("\"\""), EMIT_DEFERRED) };
    }
}

unsafe extern "C" fn on_event(_user: *mut c_void, name: Str, payload: Str) {
    let (name, payload) = unsafe { (text(name), text(payload)) };
    if name == "lp.rs.ping" {
        let guard = state::lock(&SESSION);
        let Some(s) = guard.as_ref() else { return };
        if state::ALIVE.load(Relaxed)
            && let Some(f) = s.host.emit_event
        {
            unsafe { f(s.host.ctx, Str::new("lp.ui.pong"), Str::new("\"ok\""), EMIT_DEFERRED) };
        }
    } else if name == "lp.ui.frame" {
        // a JSON string without escapes: strip the quotes
        state::set(state::parse(payload.trim_matches('"')));
    } else if name == "lp.ui.photo" {
        let job = payload.trim_matches('"');
        match photo::parse(job) {
            Some(j) => *state::lock(&state::PHOTO) = Some(j),
            None => state::lock(&state::PHOTO_DONE).push(format!("{job}|false|bad request")),
        }
    }
}

/// # Safety
/// Called by VISE with valid pointers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vise_plugin_init(host: *const Host, info: *mut PluginInfo) -> i32 {
    if host.is_null() || info.is_null() {
        return ERR_INVALID_ARG;
    }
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
    for name in ["lp.rs.ping", "lp.ui.frame", "lp.ui.photo"] {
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
            name: Str::new("leonida_ui"),
            version: Str::new(env!("CARGO_PKG_VERSION")),
            author: Str::new("Leonida Patrol"),
        });
    }
    state::STOP.store(false, Relaxed);
    state::ALIVE.store(true, Relaxed);
    let thread = std::thread::spawn(|| {
        if let Err(e) = std::panic::catch_unwind(render::run).unwrap_or_else(|_| Err("panic".into())) {
            state::note(format!("leonida_ui: renderer stopped: {e}"));
        }
        state::ALIVE.store(false, Relaxed);
    });
    *state::lock(&SESSION) = Some(Session { host, tick, events, thread: Some(thread) });
    log(host, "leonida_ui: loaded");
    OK
}

/// # Safety
/// Called by VISE with the table passed to vise_plugin_init.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vise_plugin_shutdown(_host: *const Host) {
    let Some(mut s) = state::lock(&SESSION).take() else { return };
    state::STOP.store(true, Relaxed);
    if let Some(t) = s.thread.take() {
        let _ = t.join();
    }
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
    log(s.host, "leonida_ui: shutdown");
}
