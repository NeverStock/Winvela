use std::{env, path::PathBuf};
fn main() {
    let out = env::var("OUT_DIR").unwrap();
    let arch = env::var("CARGO_CFG_TARGET_ARCH").unwrap();
    let vpn = std::process::Command::new("bash")
        .args(["scripts/vpn.sh", &arch, &out]).status().expect("Build the VPN library");
    assert!(vpn.success(), "Failed to build VPN library");
    println!("cargo:rerun-if-changed=vpn");
    println!("cargo:rerun-if-changed=scripts/vpn.sh");
    println!("cargo:rustc-link-search=native={out}");
    println!("cargo:rustc-link-lib=static=wvpn");
    println!("cargo:rustc-link-lib=framework=SystemConfiguration");
    let root =
        PathBuf::from(env::var_os("WINVELA_PREFIX").expect("Set WINVELA_PREFIX (see README)"));
    if env::var_os("CARGO_FEATURE_AUDIO_PROBE").is_some() {
        println!("cargo:rerun-if-changed=scripts/native/audio_probe.c");
        cc::Build::new()
            .file("scripts/native/audio_probe.c")
            .flag("-std=c17")
            .include(root.join("include/freerdp3"))
            .include(root.join("include/winpr3"))
            .compile("audio_probe");
    }
    println!("cargo:rerun-if-changed=native/bridge.c");
    println!("cargo:rerun-if-changed=native/audio.h");
    println!("cargo:rerun-if-changed=native/assistance.h");
    println!("cargo:rerun-if-changed=native/assistance_view.c");
    println!("cargo:rerun-if-changed=native/assistance_control.h");
    println!("cargo:rerun-if-changed=mac/Bridge.h");
    println!("cargo:rerun-if-changed=native/certificate.m");
    println!("cargo:rerun-if-changed=native/permission.m");
    println!("cargo:rustc-link-lib=framework=AVFoundation");
    println!("cargo:rerun-if-changed=native/clipboard.h");
    println!("cargo:rerun-if-env-changed=WINVELA_PREFIX");
    println!("cargo:rerun-if-changed=native/mcp.m");
    println!("cargo:rerun-if-changed=native/vault.m");
    println!("cargo:rerun-if-changed=native/keychain/Protocol.h");
    println!("cargo:rustc-link-lib=framework=Security");
    cc::Build::new()
        .file("native/vault.m")
        .file("native/mcp.m")
        .file("native/certificate.m")
        .file("native/permission.m")
        .flag("-fobjc-arc")
        .compile("winvela_file");
    println!("cargo:rustc-link-lib=framework=AppKit");
    cc::Build::new()
        .file("native/bridge.c")
        .file("native/assistance_view.c")
        .define(
            "WINVELA_AUDIO_PROBE",
            if env::var_os("CARGO_FEATURE_AUDIO_PROBE").is_some() {
                "1"
            } else {
                "0"
            },
        )
        .flag("-std=c17")
        .include(root.join("include/freerdp3"))
        .include(root.join("include/winpr3"))
        .include(root.join("include"))
        .compile("winvela_bridge");
    println!(
        "cargo:rustc-link-search=native={}",
        root.join("lib").display()
    );
    println!("cargo:rustc-link-search=native={}", root.join("lib/freerdp3").display());
    // A locally signed build has no Apple Team ID for loading third-party
    // dylibs under library validation. Keep all native dependencies static.
    for lib in [
        "freerdp-client3", "remdesk-common", "rdpsnd-common", "freerdp3", "winpr3", "ssl", "crypto",
    ] {
        let dir = if lib.ends_with("-common") { "lib/freerdp3" } else { "lib" };
        let archive = root.join(dir).join(format!("lib{lib}.a"));
        println!("cargo:rerun-if-changed={}", archive.display());
        println!("cargo:rustc-link-lib=static={lib}");
    }
    for framework in [
        "IOKit", "Carbon", "VideoToolbox", "CoreMedia", "CoreVideo", "CoreAudio", "AudioToolbox", "AVFAudio",
    ] {
        println!("cargo:rustc-link-lib=framework={framework}");
    }
    // WinPR uses __builtin_cpu_supports on Intel. Rust links its test binary
    // with -nodefaultlibs, so Clang's CPU detection runtime must be explicit.
    if env::var("TARGET").as_deref() == Ok("x86_64-apple-darwin") {
        let clang = std::process::Command::new("xcrun")
            .args(["clang", "-print-resource-dir"])
            .output()
            .expect("Locate the Apple Clang runtime");
        assert!(clang.status.success(), "Clang resource directory unavailable");
        let dir = String::from_utf8(clang.stdout).expect("Clang resource directory");
        println!("cargo:rustc-link-arg={}/lib/darwin/libclang_rt.osx.a", dir.trim());
    }
}
