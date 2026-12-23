//! The window and the drawing. Coordinates are the game's UI kit's: 1080 lines, centred.
use crate::state::{self, Cmd, Colour, STATE, STOP};
use std::collections::HashMap;
use std::sync::atomic::Ordering::Relaxed;
use std::time::{Duration, Instant};
use windows::Win32::Foundation::*;
use windows::Win32::Graphics::Direct2D::Common::*;
use windows::Win32::Graphics::Direct2D::*;
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D11::*;
use windows::Win32::Graphics::DirectComposition::*;
use windows::Win32::Graphics::DirectWrite::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::*;
use windows::Win32::Graphics::Gdi::ClientToScreen;
use windows::Win32::Graphics::Imaging::*;
use windows::Win32::System::Com::*;
use windows::Win32::System::LibraryLoader::*;
use windows::Win32::System::Threading::GetCurrentProcessId;
use windows::Win32::UI::HiDpi::*;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::*;
use windows_numerics::{Matrix3x2, Vector2};

type Res<T> = std::result::Result<T, String>;

fn err<E: std::fmt::Display>(what: &str) -> impl FnOnce(E) -> String + '_ {
    move |e| format!("{what}: {e}")
}

fn d2d(c: Colour) -> D2D1_COLOR_F {
    D2D1_COLOR_F { r: c[0], g: c[1], b: c[2], a: c[3] }
}

struct Gfx {
    swap: IDXGISwapChain1,
    dc: ID2D1DeviceContext,
    brush: ID2D1SolidColorBrush,
    write: IDWriteFactory,
    wic: IWICImagingFactory,
    folder: std::path::PathBuf,
    /// by path under the scripts folder; `None` = could not be loaded (noted once)
    pictures: HashMap<String, Option<ID2D1Bitmap>>,
    size: (i32, i32),
    // kept alive: dropping them removes the picture from the window
    _comp: (IDCompositionDevice, IDCompositionTarget, IDCompositionVisual),
}

fn rect(&[x, y, w, h]: &[f32; 4]) -> D2D_RECT_F {
    D2D_RECT_F { left: x, top: y, right: x + w, bottom: y + h }
}

impl Gfx {
    fn text(&self, cmd: &Cmd) -> Result<()> {
        let Cmd::Text { x, y, cap, face, align, wrap, gap, max_w, colour, text } = cmd else { return Ok(()) };
        let (family, weight, stretch) = match face {
            'c' => (w!("Bahnschrift"), DWRITE_FONT_WEIGHT_SEMI_BOLD, DWRITE_FONT_STRETCH_CONDENSED),
            'b' => (w!("Bahnschrift"), DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_SEMI_CONDENSED),
            _ => (w!("Segoe UI"), DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STRETCH_NORMAL),
        };
        unsafe {
            let wide: Vec<u16> = text.encode_utf16().collect();
            let mut cap = *cap;
            loop {
                // the capitals of both fonts are 0.70 of the em
                let format = self.write.CreateTextFormat(family, None, weight, DWRITE_FONT_STYLE_NORMAL, stretch, cap / 0.70, w!("en-us"))?;
                if *wrap <= 0.0 {
                    format.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP)?;
                } else {
                    format.SetLineSpacing(DWRITE_LINE_SPACING_METHOD_UNIFORM, cap * 1.45 + gap, cap * 1.1)?;
                }
                let layout = self.write.CreateTextLayout(&wide, &format, if *wrap > 0.0 { *wrap } else { 4000.0 }, 2000.0)?;
                let mut m = DWRITE_TEXT_METRICS::default();
                layout.GetMetrics(&mut m)?;
                if *max_w > 0.0 && m.width > *max_w && cap > 6.0 {
                    cap *= (*max_w / m.width).max(0.5);
                    continue;
                }
                let mut lines = vec![DWRITE_LINE_METRICS::default(); 32];
                let mut count = 0;
                layout.GetLineMetrics(Some(&mut lines), &mut count)?;
                // the layout box starts at the left edge: move it so that x is the asked-for point
                let box_w = if *wrap > 0.0 { *wrap } else { 4000.0 };
                let (alignment, left) = match align {
                    'c' => (DWRITE_TEXT_ALIGNMENT_CENTER, x - box_w / 2.0),
                    'r' => (DWRITE_TEXT_ALIGNMENT_TRAILING, x - box_w),
                    _ => (DWRITE_TEXT_ALIGNMENT_LEADING, *x),
                };
                layout.SetTextAlignment(alignment)?;
                self.brush.SetColor(&d2d(*colour));
                let origin = Vector2 { X: left, Y: y + cap - lines[0].baseline };
                self.dc.DrawTextLayout(origin, &layout, &self.brush, D2D1_DRAW_TEXT_OPTIONS_NONE);
                return Ok(());
            }
        }
    }

    /// White keeps the PNG's own colours; any other colour fills its shape (our icons are white silhouettes).
    fn picture(&mut self, path: &str, at: &[f32; 4], colour: Colour) {
        if !self.pictures.contains_key(path) {
            let file = self.folder.join(path);
            let loaded = load(&self.wic, &self.dc, &file)
                .map_err(|e| state::note(format!("leonida_ui: {} not loaded: {e}", file.display())))
                .ok();
            self.pictures.insert(path.into(), loaded);
        }
        let Some(Some(bitmap)) = self.pictures.get(path) else { return };
        let r = rect(at);
        unsafe {
            if colour[..3].iter().all(|&v| v >= 0.999) {
                self.dc.DrawBitmap(bitmap, Some(&r), colour[3], D2D1_INTERPOLATION_MODE_HIGH_QUALITY_CUBIC, None, None);
            } else {
                self.brush.SetColor(&d2d(colour));
                self.dc.SetAntialiasMode(D2D1_ANTIALIAS_MODE_ALIASED);
                self.dc.FillOpacityMask(bitmap, &self.brush, Some(&r), None);
                self.dc.SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
            }
        }
    }

    fn draw(&mut self, cmds: &[Cmd]) -> Result<()> {
        // 1080 lines, the same as the game's UI kit
        let k = self.size.1 as f32 / 1080.0;
        unsafe {
            self.dc.SetTransform(&Matrix3x2 { M11: k, M12: 0.0, M21: 0.0, M22: k, M31: 0.0, M32: 0.0 });
        }
        for cmd in cmds {
            match cmd {
                Cmd::Rect { at, radius, colour } => unsafe {
                    self.brush.SetColor(&d2d(*colour));
                    let r = rect(at);
                    if *radius > 0.0 {
                        let rr = D2D1_ROUNDED_RECT { rect: r, radiusX: *radius, radiusY: *radius };
                        self.dc.FillRoundedRectangle(&rr, &self.brush);
                    } else {
                        self.dc.FillRectangle(&r, &self.brush);
                    }
                },
                Cmd::Text { .. } => self.text(cmd)?,
                Cmd::Image { at, colour, path } => self.picture(path, at, *colour),
            }
        }
        Ok(())
    }

    fn frame(&mut self, cmds: &[Cmd]) -> Result<()> {
        unsafe {
            let surface: IDXGISurface = self.swap.GetBuffer(0)?;
            let props = D2D1_BITMAP_PROPERTIES1 {
                pixelFormat: D2D1_PIXEL_FORMAT { format: DXGI_FORMAT_B8G8R8A8_UNORM, alphaMode: D2D1_ALPHA_MODE_PREMULTIPLIED },
                dpiX: 96.0,
                dpiY: 96.0,
                bitmapOptions: D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
                ..Default::default()
            };
            let target = self.dc.CreateBitmapFromDxgiSurface(&surface, Some(&props))?;
            self.dc.SetTarget(&target);
            self.dc.BeginDraw();
            self.dc.Clear(Some(&d2d([0.0; 4])));
            let drawn = self.draw(cmds);
            self.dc.EndDraw(None, None)?;
            self.dc.SetTarget(None);
            drawn?;
            self.swap.Present(1, DXGI_PRESENT(0)).ok()
        }
    }
}

/// `<game>\scripts`, found from where this .asi lies (`<game>\plugins`).
fn picture_folder() -> Res<std::path::PathBuf> {
    unsafe {
        let mut module = HMODULE::default();
        let here = picture_folder as *const () as *const u16;
        GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            PCWSTR(here),
            &mut module,
        )
        .map_err(err("module"))?;
        let mut buf = [0u16; 1024];
        let n = GetModuleFileNameW(Some(module), &mut buf) as usize;
        let path = std::path::PathBuf::from(String::from_utf16_lossy(&buf[..n]));
        let game = path.parent().and_then(|p| p.parent()).ok_or("no game folder")?;
        Ok(game.join("scripts"))
    }
}

fn load(wic: &IWICImagingFactory, dc: &ID2D1DeviceContext, path: &std::path::Path) -> Result<ID2D1Bitmap> {
    unsafe {
        let file = HSTRING::from(path.as_os_str());
        let decoder = wic.CreateDecoderFromFilename(&file, None, GENERIC_READ, WICDecodeMetadataCacheOnLoad)?;
        let frame = decoder.GetFrame(0)?;
        let conv = wic.CreateFormatConverter()?;
        conv.Initialize(&frame, &GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, None, 0.0, WICBitmapPaletteTypeCustom)?;
        Ok(dc.CreateBitmapFromWicBitmap(&conv, None)?.into())
    }
}

fn graphics(hwnd: HWND, size: (i32, i32)) -> Res<Gfx> {
    unsafe {
        let mut d3d = None;
        D3D11CreateDevice(
            None,
            D3D_DRIVER_TYPE_HARDWARE,
            HMODULE::default(),
            D3D11_CREATE_DEVICE_BGRA_SUPPORT,
            None,
            D3D11_SDK_VERSION,
            Some(&mut d3d),
            None,
            None,
        )
        .map_err(err("D3D11"))?;
        let dxgi: IDXGIDevice = d3d.ok_or("no device")?.cast().map_err(err("DXGI"))?;
        let factory: IDXGIFactory2 = dxgi.GetAdapter().and_then(|a| a.GetParent()).map_err(err("factory"))?;
        let desc = DXGI_SWAP_CHAIN_DESC1 {
            Width: size.0 as u32,
            Height: size.1 as u32,
            Format: DXGI_FORMAT_B8G8R8A8_UNORM,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT,
            BufferCount: 2,
            SwapEffect: DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL,
            AlphaMode: DXGI_ALPHA_MODE_PREMULTIPLIED,
            ..Default::default()
        };
        let swap = factory.CreateSwapChainForComposition(&dxgi, &desc, None).map_err(err("swap chain"))?;
        let factory2d: ID2D1Factory1 = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, None).map_err(err("D2D"))?;
        let dc = factory2d
            .CreateDevice(&dxgi)
            .and_then(|d| d.CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE))
            .map_err(err("D2D context"))?;
        dc.SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        let brush = dc.CreateSolidColorBrush(&d2d([1.0; 4]), None).map_err(err("brush"))?;
        let write: IDWriteFactory = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED).map_err(err("DirectWrite"))?;
        let comp: IDCompositionDevice = DCompositionCreateDevice(&dxgi).map_err(err("composition"))?;
        let target = comp.CreateTargetForHwnd(hwnd, true).map_err(err("composition target"))?;
        let visual = comp.CreateVisual().map_err(err("visual"))?;
        visual.SetContent(&swap).map_err(err("content"))?;
        target.SetRoot(&visual).map_err(err("root"))?;
        comp.Commit().map_err(err("commit"))?;
        let wic: IWICImagingFactory = CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER).map_err(err("WIC"))?;
        let folder = picture_folder()?;
        Ok(Gfx { swap, dc, brush, write, wic, folder, pictures: HashMap::new(), size, _comp: (comp, target, visual) })
    }
}

unsafe extern "system" fn largest(hwnd: HWND, out: LPARAM) -> BOOL {
    unsafe {
        let (mut pid, mut r) = (0u32, RECT::default());
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        let ours = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOOLWINDOW.0 != 0;
        if pid == GetCurrentProcessId() && !ours && IsWindowVisible(hwnd).as_bool() && GetClientRect(hwnd, &mut r).is_ok() {
            let best = &mut *(out.0 as *mut (HWND, i64));
            let area = i64::from(r.right) * i64::from(r.bottom);
            if area > best.1 {
                *best = (hwnd, area);
            }
        }
    }
    true.into()
}

/// The game window and its client area on screen, unless it is minimised. Not "only while in front": a screenshot
/// tool takes the focus before it takes the picture.
fn game_area() -> Option<(HWND, (i32, i32, i32, i32))> {
    unsafe {
        let mut best = (HWND::default(), 0i64);
        let _ = EnumWindows(Some(largest), LPARAM(&raw mut best as isize));
        if best.1 == 0 || IsIconic(best.0).as_bool() {
            return None;
        }
        let (mut r, mut p) = (RECT::default(), POINT::default());
        GetClientRect(best.0, &mut r).ok()?;
        ClientToScreen(best.0, &mut p).ok().ok()?;
        (r.right >= 320 && r.bottom >= 200).then_some((best.0, (p.x, p.y, r.right, r.bottom)))
    }
}

/// Keeps our window directly above the game's: what covers the game also covers us.
fn stack_above(hwnd: HWND, game: HWND) {
    unsafe {
        let topmost = |w: HWND| GetWindowLongW(w, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0 != 0;
        let above = GetWindow(game, GW_HWNDPREV).unwrap_or_default();
        if above == hwnd {
            return;
        }
        // behind a topmost window we would turn topmost ourselves
        let after = if above.is_invalid() || (topmost(above) && !topmost(game)) {
            if topmost(game) { HWND_TOPMOST } else { HWND_TOP }
        } else {
            above
        };
        let _ = SetWindowPos(hwnd, Some(after), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
}

unsafe extern "system" fn window_proc(hwnd: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    unsafe { DefWindowProcW(hwnd, msg, w, l) }
}

pub fn run() -> Res<()> {
    unsafe {
        SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().map_err(err("COM"))?;
        let instance: HINSTANCE = GetModuleHandleW(None).map_err(err("instance"))?.into();
        let class = w!("LeonidaUiOverlay");
        let wc = WNDCLASSW { lpfnWndProc: Some(window_proc), hInstance: instance, lpszClassName: class, ..Default::default() };
        if RegisterClassW(&wc) == 0 {
            return Err("window class".into());
        }
        // click-through, never focused, not in the taskbar
        let hwnd = CreateWindowExW(
            WS_EX_TRANSPARENT | WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_NOREDIRECTIONBITMAP,
            class,
            w!("Leonida UI"),
            WS_POPUP,
            0,
            0,
            16,
            16,
            None,
            None,
            Some(instance),
            None,
        )
        .map_err(err("window"))?;
        SetLayeredWindowAttributes(hwnd, COLORREF(0), 255, LWA_ALPHA).map_err(err("layered"))?;
        let result = serve(hwnd);
        let _ = DestroyWindow(hwnd);
        let _ = UnregisterClassW(class, Some(instance));
        result
    }
}

fn serve(hwnd: HWND) -> Res<()> {
    let mut gfx: Option<Gfx> = None;
    let mut shown: Option<(Vec<Cmd>, (i32, i32, i32, i32))> = None;
    let (mut frames, mut spent) = (0u32, Duration::ZERO);
    let folder = picture_folder()?;
    crate::photo::tidy(&folder);
    while !STOP.load(Relaxed) {
        // an ID photo: hide our window, let Windows show a frame or two without it, then take the picture
        let job = state::lock(&state::PHOTO).take();
        if let Some(job) = job {
            unsafe {
                let _ = ShowWindow(hwnd, SW_HIDE);
            }
            shown = None; // drawn again after the picture
            std::thread::sleep(Duration::from_millis(90));
            let answer = match game_area() {
                None => format!("{}|false|the game window is not on screen", job.path),
                Some((_, area)) => match crate::photo::take(&job, area, &folder) {
                    Ok(()) => format!("{}|true|ok", job.path),
                    Err(e) => format!("{}|false|{e}", job.path),
                },
            };
            // a new file: drop a stale picture of that name so the next draw loads it
            if let Some(g) = &mut gfx {
                g.pictures.remove(&job.path);
            }
            state::note(format!("leonida_ui: photo {answer}"));
            state::lock(&state::PHOTO_DONE).push(answer);
            continue;
        }
        unsafe {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                DispatchMessageW(&msg);
            }
        }
        let wanted = state::lock(&STATE)
            .as_ref()
            .filter(|(at, _)| at.elapsed() < Duration::from_millis(500))
            .map(|(_, b)| b.clone())
            .and_then(|b| game_area().map(|(game, area)| (game, b, area)));
        // the z-order changes without the picture changing (the game is clicked, another window comes up)
        let game = wanted.as_ref().map(|w| w.0);
        let wanted = wanted.map(|(_, b, area)| (b, area));
        if wanted == shown {
            if let Some(game) = game {
                stack_above(hwnd, game);
            }
            std::thread::sleep(Duration::from_millis(if shown.is_some() { 4 } else { 15 }));
            continue;
        }
        match &wanted {
            None => unsafe {
                let _ = ShowWindow(hwnd, SW_HIDE);
                if frames > 0 {
                    state::note(format!("leonida_ui: {frames} frames, {:.1} ms each", spent.as_secs_f64() * 1000.0 / f64::from(frames)));
                    (frames, spent) = (0, Duration::ZERO);
                }
            },
            Some((b, (x, y, w, h))) => {
                if gfx.as_ref().is_none_or(|g| g.size != (*w, *h)) {
                    drop(gfx.take()); // a window takes one composition target
                    gfx = Some(graphics(hwnd, (*w, *h))?);
                }
                let start = Instant::now();
                if let Some(g) = &mut gfx {
                    g.frame(b).map_err(err("frame"))?;
                }
                frames += 1;
                spent += start.elapsed();
                unsafe {
                    SetWindowPos(hwnd, None, *x, *y, *w, *h, SWP_NOACTIVATE | SWP_NOZORDER | SWP_SHOWWINDOW)
                        .map_err(err("place"))?;
                }
                if let Some(game) = game {
                    stack_above(hwnd, game);
                }
            }
        }
        shown = wanted;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `UI_SHOT=<file.bmp> UI_FRAME=<draw list> cargo test -- --ignored` (pictures from target/*/scripts), on a dark grey ground.
    #[test]
    #[ignore]
    fn shot() {
        let out = std::env::var("UI_SHOT").expect("UI_SHOT");
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().unwrap();
            let hwnd = CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP, w!("STATIC"), w!("shot"), WS_POPUP, 0, 0, 16, 16, None, None, None, None).unwrap();
            let (w, h) = (2560, 1440);
            let mut g = graphics(hwnd, (w, h)).unwrap();
            let b = crate::state::parse(&std::env::var("UI_FRAME").expect("UI_FRAME"));
            assert!(!b.is_empty());
            g.frame(&b).unwrap();
            g.frame(&b).unwrap();
            assert!(state::lock(&state::LOG).is_empty(), "{:?}", state::lock(&state::LOG));
            let buffer: ID3D11Texture2D = g.swap.GetBuffer(0).unwrap();
            let device = buffer.GetDevice().unwrap();
            let ctx = device.GetImmediateContext().unwrap();
            let mut desc = D3D11_TEXTURE2D_DESC::default();
            buffer.GetDesc(&mut desc);
            (desc.Usage, desc.BindFlags, desc.CPUAccessFlags, desc.MiscFlags) =
                (D3D11_USAGE_STAGING, 0, D3D11_CPU_ACCESS_READ.0 as u32, 0);
            let mut staging = None;
            device.CreateTexture2D(&desc, None, Some(&mut staging)).unwrap();
            let staging = staging.unwrap();
            ctx.CopyResource(&staging, &buffer);
            let mut map = D3D11_MAPPED_SUBRESOURCE::default();
            ctx.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut map)).unwrap();
            let mut bmp = Vec::new();
            bmp.extend_from_slice(b"BM");
            for v in [54 + w * h * 4, 0, 54, 40, w, -h, 1 | (32 << 16), 0, w * h * 4, 0, 0, 0, 0] {
                bmp.extend_from_slice(&v.to_le_bytes());
            }
            for row in 0..h as usize {
                let line = std::slice::from_raw_parts((map.pData as *const u8).add(row * map.RowPitch as usize), w as usize * 4);
                for p in line.chunks(4) {
                    let under = 60 * (255 - p[3] as u32) / 255;
                    bmp.extend([p[0], p[1], p[2], 255]);
                    let at = bmp.len() - 4;
                    for c in &mut bmp[at..at + 3] {
                        *c = (*c as u32 + under).min(255) as u8;
                    }
                }
            }
            std::fs::write(out, bmp).unwrap();
        }
    }
}
