//! A fake VISE host for the module tests. Its state is per test file, so keep one #[test] per file.
#![allow(dead_code)]
use leonida_rs::{ffi::*, vise_plugin_init, vise_plugin_shutdown};
use std::ffi::c_void;
use std::sync::Mutex;

/// What a native answers; by default every call returns 1 in the first slot.
pub static REPLY: Mutex<Option<fn(u64, &mut NativeCtx)>> = Mutex::new(None);
static CALLS: Mutex<Vec<(u64, Vec<u64>)>> = Mutex::new(Vec::new());
static SEEN: Mutex<Vec<String>> = Mutex::new(Vec::new());
static NAMES: Mutex<Vec<String>> = Mutex::new(Vec::new());
static MISSING: Mutex<Option<&str>> = Mutex::new(None);
static HOOKS: Mutex<(Option<TickFn>, Option<EventFn>)> = Mutex::new((None, None));
static SUBSCRIBED: Mutex<Vec<String>> = Mutex::new(Vec::new());

unsafe fn text(s: Str) -> String {
    if s.len == 0 {
        return String::new();
    }
    String::from_utf8_lossy(unsafe { std::slice::from_raw_parts(s.data, s.len) }).into_owned()
}
unsafe extern "C" fn log(_: *mut c_void, _: i32, m: Str) {
    SEEN.lock().unwrap().push(unsafe { text(m) })
}
unsafe extern "C" fn reg(_: *mut c_void, f: TickFn, _: *mut c_void, _: *mut Handle) -> i32 {
    HOOKS.lock().unwrap().0 = Some(f);
    OK
}
unsafe extern "C" fn drop_handle(_: *mut c_void, _: Handle) -> i32 {
    OK
}
unsafe extern "C" fn sub(_: *mut c_void, n: Str, f: EventFn, _: *mut c_void, _: *mut Handle) -> i32 {
    SUBSCRIBED.lock().unwrap().push(unsafe { text(n) });
    HOOKS.lock().unwrap().1 = Some(f);
    OK
}
unsafe extern "C" fn emit(_: *mut c_void, n: Str, payload: Str, flags: u32) -> i32 {
    assert_eq!(flags, EMIT_DEFERRED, "an immediate emit can deadlock the plugin");
    SEEN.lock().unwrap().push(unsafe { format!("{} {}", text(n), text(payload)) });
    OK
}
// hashes count up from 1 in the order the names are first asked for
unsafe extern "C" fn resolve(_: *mut c_void, n: Str, out: *mut u64) -> i32 {
    let name = unsafe { text(n) };
    if *MISSING.lock().unwrap() == Some(name.as_str()) {
        return ERR_INVALID_ARG;
    }
    let mut names = NAMES.lock().unwrap();
    let at = names.iter().position(|x| *x == name).unwrap_or_else(|| {
        names.push(name);
        names.len() - 1
    });
    unsafe { *out = at as u64 + 1 };
    OK
}
unsafe extern "C" fn invoke(_: *mut c_void, hash: u64, c: *mut NativeCtx) -> i32 {
    let c = unsafe { &mut *c };
    CALLS.lock().unwrap().push((hash, c.args[..c.arg_count as usize].to_vec()));
    match *REPLY.lock().unwrap() {
        Some(reply) => reply(hash, c),
        None => c.returns[0] = 1,
    }
    OK
}

pub struct Loaded {
    host: &'static Host,
    tick: TickFn,
    event: EventFn,
}

pub fn load() -> Loaded {
    let n = std::ptr::null();
    let host: &'static Host = Box::leak(Box::new(Host {
        size: size_of::<Host>() as u32, abi_major: 1, abi_minor: 8, ctx: std::ptr::null_mut(),
        log: Some(log), register_tick: Some(reg), unregister_tick: Some(drop_handle),
        query_capability: n, register_ui: n, unregister_ui: n, invoke_native: Some(invoke), invoke_interface: n,
        resolve_native_name: Some(resolve), is_menu_open: n, target_image: n,
        subscribe_event: Some(sub), unsubscribe_event: Some(drop_handle), emit_event: Some(emit),
    }));
    let mut info: PluginInfo = unsafe { std::mem::zeroed() };
    assert_eq!(unsafe { vise_plugin_init(host, &mut info) }, OK);
    let (tick, event) = *HOOKS.lock().unwrap();
    Loaded { host, tick: tick.unwrap(), event: event.unwrap() }
}

impl Loaded {
    /// An event from Luau; fails on one the plugin did not subscribe to.
    pub fn send(&self, name: &str, body: &str) {
        assert!(SUBSCRIBED.lock().unwrap().iter().any(|s| s == name), "not subscribed: {name}");
        unsafe { (self.event)(std::ptr::null_mut(), Str::new(name), Str::new(body)) }
    }
    pub fn run(&self, dt: f64) {
        unsafe { (self.tick)(std::ptr::null_mut(), dt) }
    }
    pub fn shutdown(&self) {
        unsafe { vise_plugin_shutdown(self.host) }
    }
}

/// Native calls since the last take: (hash, argument slots).
pub fn take_calls() -> Vec<(u64, Vec<u64>)> {
    std::mem::take(&mut *CALLS.lock().unwrap())
}
/// Log lines and emitted events since the last call.
pub fn seen() -> Vec<String> {
    std::mem::take(&mut *SEEN.lock().unwrap())
}
/// The hash the fake host gave this native.
pub fn hash(name: &str) -> u64 {
    NAMES.lock().unwrap().iter().position(|x| x == name).expect("never resolved") as u64 + 1
}
pub fn set_missing(name: Option<&'static str>) {
    *MISSING.lock().unwrap() = name;
}
