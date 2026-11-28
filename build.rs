fn main() {
    let resource = std::fs::canonicalize("game_mode_icon.res")
        .expect("game_mode_icon.res is required to embed the application icon");
    println!("cargo:rustc-link-arg-bin=ExplorerGameMode={}", resource.display());
    println!("cargo:rerun-if-changed=game_mode_icon.res");
    println!("cargo:rerun-if-changed=game_mode_icon.ico");
    println!("cargo:rerun-if-changed=app.rc");
}
