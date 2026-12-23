//! ID photos: during the script's face close-up, a crop of the screen around the person's face is saved as a PNG
//! under `scripts\leonida_responder\photos`, and the ID card and the in-car computer show it.
//!
//! The picture comes from DXGI desktop duplication (what Windows shows on the monitor), so nothing in the game is
//! hooked. Our own window is hidden for the capture (see `render::serve`). The crop is given in fractions of the
//! game's client area; the PNG is scaled to `out_w` x `out_h` and written with WIC. HDR desktops (no 8-bit BGRA
//! frame) are refused with a message.
use std::path::Path;
use windows::Win32::Foundation::*;
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D11::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::*;
use windows::Win32::Graphics::Imaging::*;
use windows::Win32::System::Com::*;
use windows::core::*;

/// What the script asked for: centre and height of the crop as fractions of the game area, the width/height ratio
/// of the picture, its size in pixels, and where to write it (under the scripts folder).
#[derive(Clone, Debug, PartialEq)]
pub struct Job {
    pub cx: f32,
    pub cy: f32,
    pub h: f32,
    pub out_w: u32,
    pub out_h: u32,
    pub path: String,
}

/// "cx|cy|h|out_w|out_h|path" (the payload of `lp.ui.photo`, quotes already stripped)
pub fn parse(s: &str) -> Option<Job> {
    let f: Vec<&str> = s.split('|').collect();
    let [cx, cy, h, w, hh, path] = f[..] else { return None };
    let num = |v: &str| v.parse::<f32>().ok().filter(|x| x.is_finite());
    let job = Job {
        cx: num(cx)?.clamp(0.0, 1.0),
        cy: num(cy)?.clamp(0.0, 1.0),
        h: num(h)?.clamp(0.05, 1.0),
        out_w: w.parse().ok().filter(|&v| (16..=1024).contains(&v))?,
        out_h: hh.parse().ok().filter(|&v| (16..=1024).contains(&v))?,
        path: path.into(),
    };
    let safe = !job.path.contains("..") && !job.path.contains(':') && job.path.to_ascii_lowercase().ends_with(".png");
    safe.then_some(job)
}

type Res<T> = std::result::Result<T, String>;

fn err<E: std::fmt::Display>(what: &str) -> impl FnOnce(E) -> String + '_ {
    move |e| format!("{what}: {e}")
}

/// The crop in screen pixels: (left, top, width, height), inside `area` (x, y, w, h of the game's client area).
pub fn crop(job: &Job, area: (i32, i32, i32, i32)) -> (i32, i32, i32, i32) {
    let (ax, ay, aw, ah) = area;
    let h = ((ah as f32) * job.h).round().max(16.0) as i32;
    let w = ((h as f32) * job.out_w as f32 / job.out_h as f32).round().max(16.0) as i32;
    let w = w.min(aw);
    let h = h.min(ah);
    let left = (ax as f32 + aw as f32 * job.cx - w as f32 / 2.0).round() as i32;
    let top = (ay as f32 + ah as f32 * job.cy - h as f32 / 2.0).round() as i32;
    (left.clamp(ax, ax + aw - w), top.clamp(ay, ay + ah - h), w, h)
}

/// Deletes ID photos older than two days (each session makes new ones).
pub fn tidy(folder: &Path) {
    let Ok(dir) = std::fs::read_dir(folder.join("leonida_responder").join("photos")) else { return };
    let old = std::time::Duration::from_secs(2 * 24 * 3600);
    for entry in dir.flatten() {
        let path = entry.path();
        let png = path.extension().is_some_and(|e| e.eq_ignore_ascii_case("png"));
        let aged = entry.metadata().and_then(|m| m.modified()).ok().and_then(|t| t.elapsed().ok()).is_some_and(|age| age > old);
        if png && aged {
            let _ = std::fs::remove_file(path);
        }
    }
}

/// Takes the picture and writes the PNG. `folder` is the scripts folder.
pub fn take(job: &Job, area: (i32, i32, i32, i32), folder: &Path) -> Res<()> {
    let (left, top, w, h) = crop(job, area);
    let pixels = grab(left, top, w, h)?;
    let file = folder.join(&job.path);
    if let Some(dir) = file.parent() {
        std::fs::create_dir_all(dir).map_err(err("folder"))?;
    }
    save(&pixels, w as u32, h as u32, job.out_w, job.out_h, &file)
}

/// BGRA pixels of a screen rectangle, from the monitor that holds its centre.
fn grab(left: i32, top: i32, w: i32, h: i32) -> Res<Vec<u8>> {
    unsafe {
        let factory: IDXGIFactory1 = CreateDXGIFactory1().map_err(err("DXGI factory"))?;
        let (cx, cy) = (left + w / 2, top + h / 2);
        let mut found: Option<(IDXGIAdapter1, IDXGIOutput, RECT)> = None;
        let mut a = 0;
        'adapters: while let Ok(adapter) = factory.EnumAdapters1(a) {
            let mut o = 0;
            while let Ok(output) = adapter.EnumOutputs(o) {
                if let Ok(desc) = output.GetDesc() {
                    let r = desc.DesktopCoordinates;
                    if cx >= r.left && cx < r.right && cy >= r.top && cy < r.bottom {
                        found = Some((adapter.clone(), output, r));
                        break 'adapters;
                    }
                }
                o += 1;
            }
            a += 1;
        }
        let (adapter, output, screen) = found.ok_or("no monitor shows the game")?;
        let mut device = None;
        let mut context = None;
        D3D11CreateDevice(
            &adapter,
            D3D_DRIVER_TYPE_UNKNOWN,
            HMODULE::default(),
            D3D11_CREATE_DEVICE_BGRA_SUPPORT,
            None,
            D3D11_SDK_VERSION,
            Some(&mut device),
            None,
            Some(&mut context),
        )
        .map_err(err("D3D11"))?;
        let device: ID3D11Device = device.ok_or("no device")?;
        let context: ID3D11DeviceContext = context.ok_or("no context")?;
        let output1: IDXGIOutput1 = output.cast().map_err(err("output"))?;
        let dup = output1.DuplicateOutput(&device).map_err(err("duplication"))?;
        // the first frames can be empty (nothing presented since the duplication started)
        let mut frame: Option<IDXGIResource> = None;
        for _ in 0..12 {
            let mut info = DXGI_OUTDUPL_FRAME_INFO::default();
            let mut res: Option<IDXGIResource> = None;
            match dup.AcquireNextFrame(120, &mut info, &mut res) {
                Ok(()) => {
                    if info.LastPresentTime != 0 && res.is_some() {
                        frame = res;
                        break;
                    }
                    let _ = dup.ReleaseFrame();
                }
                Err(e) if e.code() == DXGI_ERROR_WAIT_TIMEOUT => {}
                Err(e) => return Err(format!("frame: {e}")),
            }
        }
        let frame = frame.ok_or("no new frame from the monitor")?;
        let texture: ID3D11Texture2D = frame.cast().map_err(err("frame texture"))?;
        let mut desc = D3D11_TEXTURE2D_DESC::default();
        texture.GetDesc(&mut desc);
        if desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM && desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM_SRGB {
            let _ = dup.ReleaseFrame();
            return Err(format!("the desktop is not 8-bit colour (format {:?}, HDR on?)", desc.Format));
        }
        let staging_desc = D3D11_TEXTURE2D_DESC {
            Width: w as u32,
            Height: h as u32,
            MipLevels: 1,
            ArraySize: 1,
            Format: desc.Format,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Usage: D3D11_USAGE_STAGING,
            BindFlags: 0,
            CPUAccessFlags: D3D11_CPU_ACCESS_READ.0 as u32,
            MiscFlags: 0,
        };
        let mut staging = None;
        device.CreateTexture2D(&staging_desc, None, Some(&mut staging)).map_err(err("staging"))?;
        let staging: ID3D11Texture2D = staging.ok_or("no staging texture")?;
        let (sx, sy) = ((left - screen.left).max(0) as u32, (top - screen.top).max(0) as u32);
        let b = D3D11_BOX { left: sx, top: sy, front: 0, right: sx + w as u32, bottom: sy + h as u32, back: 1 };
        context.CopySubresourceRegion(&staging, 0, 0, 0, 0, &texture, 0, Some(&b));
        let _ = dup.ReleaseFrame();
        let mut map = D3D11_MAPPED_SUBRESOURCE::default();
        context.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut map)).map_err(err("map"))?;
        let mut out = Vec::with_capacity((w * h * 4) as usize);
        for row in 0..h as usize {
            let line = std::slice::from_raw_parts((map.pData as *const u8).add(row * map.RowPitch as usize), w as usize * 4);
            for p in line.chunks(4) {
                out.extend_from_slice(&[p[0], p[1], p[2], 255]);
            }
        }
        context.Unmap(&staging, 0);
        Ok(out)
    }
}

/// Scales the BGRA pixels to out_w x out_h and writes a PNG.
fn save(pixels: &[u8], w: u32, h: u32, out_w: u32, out_h: u32, file: &Path) -> Res<()> {
    unsafe {
        let wic: IWICImagingFactory =
            CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER).map_err(err("WIC"))?;
        let bitmap = wic
            .CreateBitmapFromMemory(w, h, &GUID_WICPixelFormat32bppBGRA, w * 4, pixels)
            .map_err(err("bitmap"))?;
        let scaler = wic.CreateBitmapScaler().map_err(err("scaler"))?;
        scaler.Initialize(&bitmap, out_w, out_h, WICBitmapInterpolationModeHighQualityCubic).map_err(err("scale"))?;
        let stream = wic.CreateStream().map_err(err("stream"))?;
        let name = HSTRING::from(file.as_os_str());
        stream.InitializeFromFilename(&name, GENERIC_WRITE.0).map_err(err("file"))?;
        let encoder = wic.CreateEncoder(&GUID_ContainerFormatPng, std::ptr::null()).map_err(err("encoder"))?;
        encoder.Initialize(&stream, WICBitmapEncoderNoCache).map_err(err("encoder init"))?;
        let mut frame = None;
        let mut options = None;
        encoder.CreateNewFrame(&mut frame, &mut options).map_err(err("frame"))?;
        let frame: IWICBitmapFrameEncode = frame.ok_or("no frame")?;
        frame.Initialize(options.as_ref()).map_err(err("frame init"))?;
        frame.SetSize(out_w, out_h).map_err(err("size"))?;
        let mut format = GUID_WICPixelFormat32bppBGRA;
        frame.SetPixelFormat(&mut format).map_err(err("pixel format"))?;
        frame.WriteSource(&scaler, std::ptr::null()).map_err(err("write"))?;
        frame.Commit().map_err(err("commit frame"))?;
        encoder.Commit().map_err(err("commit"))?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_and_crops() {
        let job = parse("0.5|0.45|0.6|240|296|leonida_responder/photos/a1.png").unwrap();
        assert_eq!(job.out_w, 240);
        assert!(parse("0.5|0.45|0.6|240|296|../evil.png").is_none());
        assert!(parse("0.5|0.45|0.6|240|296|c:/x.png").is_none());
        assert!(parse("0.5|0.45|0.6|240|296|photo.bmp").is_none());
        // 2560x1440 game at (0, 0): 864 high, 700 wide, centred on (1280, 648)
        let (l, t, w, h) = crop(&job, (0, 0, 2560, 1440));
        assert_eq!((w, h), (701, 864));
        assert_eq!((l + w / 2, t + h / 2), (1280, 648));
        // never outside the game area
        let edge = parse("0.0|0.0|0.6|240|296|a.png").unwrap();
        let (l, t, _, _) = crop(&edge, (100, 50, 2560, 1440));
        assert_eq!((l, t), (100, 50));
    }
}
