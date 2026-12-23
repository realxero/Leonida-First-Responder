//! Hand-written prefix of the VISE C ABI (vise.h of the 0.8.0 Developer SDK, ABI 1.8).
//! Field order matches vise_host_api_v1 up to emit_event (vise.h lines 332-431).
use std::ffi::c_void;

pub const ABI_MAJOR: u16 = 1;
/// Newest function used here (emit_event) is ABI 1.3 (the header itself is 1.8).
/// All used slots are filled by VISE 0.8.0, the installer's minimum.
pub const ABI_MINOR_NEEDED: u16 = 3;
pub const OK: i32 = 0;
pub const ERR_INVALID_ARG: i32 = 1;
pub const ERR_ABI_MISMATCH: i32 = 2;
pub const LOG_INFO: i32 = 2;
/// VISE_EVENT_EMIT_DEFERRED (vise.h)
pub const EMIT_DEFERRED: u32 = 1;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct Str {
    pub data: *const u8,
    pub len: usize,
}
impl Str {
    pub const fn new(s: &str) -> Str {
        Str { data: s.as_ptr(), len: s.len() }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Handle {
    pub id: u32,
    pub generation: u32,
}

pub type TickFn = unsafe extern "C" fn(*mut c_void, f64);
pub type EventFn = unsafe extern "C" fn(*mut c_void, Str, Str);
/// Slots this spike never calls keep their place as opaque pointers.
pub type Unused = *const c_void;

#[repr(C)]
pub struct Host {
    pub size: u32,
    pub abi_major: u16,
    pub abi_minor: u16,
    pub ctx: *mut c_void,
    pub log: Option<unsafe extern "C" fn(*mut c_void, i32, Str)>,
    pub register_tick: Option<unsafe extern "C" fn(*mut c_void, TickFn, *mut c_void, *mut Handle) -> i32>,
    pub unregister_tick: Option<unsafe extern "C" fn(*mut c_void, Handle) -> i32>,
    pub query_capability: Unused,
    pub register_ui: Unused,
    pub unregister_ui: Unused,
    pub invoke_native: Option<unsafe extern "C" fn(*mut c_void, u64, *mut NativeCtx) -> i32>,
    pub invoke_interface: Unused,
    pub resolve_native_name: Option<unsafe extern "C" fn(*mut c_void, Str, *mut u64) -> i32>,
    pub is_menu_open: Unused,
    pub target_image: Unused,
    pub subscribe_event: Option<unsafe extern "C" fn(*mut c_void, Str, EventFn, *mut c_void, *mut Handle) -> i32>,
    pub unsubscribe_event: Option<unsafe extern "C" fn(*mut c_void, Handle) -> i32>,
    pub emit_event: Option<unsafe extern "C" fn(*mut c_void, Str, Str, u32) -> i32>,
}

#[repr(C)]
pub struct NativeCtx {
    pub size: u32,
    pub arg_count: u32,
    pub return_count: u32,
    pub flags: u32,
    pub args: [u64; 32],
    pub returns: [u64; 4],
}

#[repr(C)]
pub struct PluginInfo {
    pub size: u32,
    pub abi_major: u16,
    pub abi_minor: u16,
    pub name: Str,
    pub version: Str,
    pub author: Str,
}

const _: () = assert!(std::mem::size_of::<Host>() == 16 + 14 * 8);
const _: () = assert!(std::mem::size_of::<PluginInfo>() == 8 + 3 * 16);
const _: () = assert!(std::mem::size_of::<NativeCtx>() == 16 + 36 * 8);
