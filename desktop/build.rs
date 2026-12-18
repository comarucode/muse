// The Windows build carries the Muse icon and its name in the .exe.
use image::codecs::ico::{IcoEncoder, IcoFrame};
use image::ExtendedColorType;

fn main() {
    println!("cargo:rerun-if-changed=assets/icon.png");
    println!("cargo:rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    let out = std::path::PathBuf::from(std::env::var("OUT_DIR").unwrap());
    let img = image::open("assets/icon.png").expect("assets/icon.png");
    let frames: Vec<IcoFrame> = [16u32, 24, 32, 48, 64, 128, 256]
        .iter()
        .map(|&side| {
            let px = img.resize_exact(side, side, image::imageops::FilterType::Lanczos3).to_rgba8();
            IcoFrame::as_png(px.as_raw(), side, side, ExtendedColorType::Rgba8).unwrap()
        })
        .collect();
    let ico = out.join("muse.ico");
    IcoEncoder::new(std::fs::File::create(&ico).unwrap()).encode_images(&frames).unwrap();
    let version = env!("CARGO_PKG_VERSION");
    let nums: Vec<&str> = version.split('.').collect();
    let comma = format!("{},{},{},0", nums[0], nums[1], nums[2]);
    let rc = out.join("muse.rc");
    std::fs::write(
        &rc,
        format!(
            r#"1 ICON "{icon}"
1 VERSIONINFO
FILEVERSION {comma}
PRODUCTVERSION {comma}
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "041904B0"
    BEGIN
      VALUE "CompanyName", "Comaru | Code"
      VALUE "FileDescription", "Muse"
      VALUE "ProductName", "Muse"
      VALUE "FileVersion", "{version}"
      VALUE "ProductVersion", "{version}"
      VALUE "OriginalFilename", "Muse.exe"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x419, 1200
  END
END
"#,
            icon = ico.display().to_string().replace('\\', "\\\\"),
        ),
    )
    .unwrap();
    embed_resource::compile(&rc, embed_resource::NONE).manifest_optional().unwrap();
}
