fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        cc::Build::new()
            .file("native/macos.m")
            .file("native/menu.m")
            .file("native/status_panel.m")
            .file("native/notch_shared.m")
            .file("native/notch.m")
            .file("native/notch_audio.m")
            .file("native/notch_search.m")
            .file("native/notch_rules.m")
            .file("native/notch_drawer.m")
            .file("native/notch_suggestions.m")
            .file("native/spotify.m")
            .flag("-fobjc-arc")
            .flag("-mmacosx-version-min=12.0")
            .compile("deskody_native");
        for framework in [
            "Cocoa",
            "ApplicationServices",
            "CoreAudio",
            "ImageIO",
            "QuartzCore",
            "Security",
            "ServiceManagement",
        ] {
            println!("cargo:rustc-link-lib=framework={framework}");
        }
        println!("cargo:rerun-if-changed=native/macos.m");
        println!("cargo:rerun-if-changed=native/menu.m");
        println!("cargo:rerun-if-changed=native/menu.h");
        println!("cargo:rerun-if-changed=native/status_panel.m");
        println!("cargo:rerun-if-changed=native/status_panel.h");
        println!("cargo:rerun-if-changed=native/notch_shared.m");
        println!("cargo:rerun-if-changed=native/notch_shared.h");
        println!("cargo:rerun-if-changed=native/notch.m");
        println!("cargo:rerun-if-changed=native/notch.h");
        println!("cargo:rerun-if-changed=native/notch_audio.m");
        println!("cargo:rerun-if-changed=native/notch_audio.h");
        println!("cargo:rerun-if-changed=native/notch_search.m");
        println!("cargo:rerun-if-changed=native/notch_search.h");
        println!("cargo:rerun-if-changed=native/notch_rules.m");
        println!("cargo:rerun-if-changed=native/notch_rules.h");
        println!("cargo:rerun-if-changed=native/notch_drawer.m");
        println!("cargo:rerun-if-changed=native/notch_drawer.h");
        println!("cargo:rerun-if-changed=native/notch_suggestions.m");
        println!("cargo:rerun-if-changed=native/notch_suggestions.h");
        println!("cargo:rerun-if-changed=native/rules.h");
        println!("cargo:rerun-if-changed=native/spotify.m");
    }
    if std::env::var_os("CARGO_FEATURE_DESKTOP").is_some() {
        tauri_build::build();
    }
}
