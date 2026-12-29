use medicine_backend::{Config, build_state, router};

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt().init();
    let cfg = Config::from_env().unwrap_or_else(|e| {
        eprintln!("Lỗi cấu hình: {e}");
        std::process::exit(1);
    });
    let listen = cfg.listen;
    let state = build_state(cfg).await.unwrap_or_else(|e| {
        eprintln!("Lỗi khởi động: {e}");
        std::process::exit(1);
    });
    let sweep = state.clone();
    tokio::spawn(async move {
        if medicine_backend::purge_orphans(&sweep).await.is_err() {
            tracing::warn!("chưa dọn được bản ghi mồ côi");
        }
    });
    let listener = tokio::net::TcpListener::bind(listen).await.unwrap_or_else(|e| {
        eprintln!("Không lắng nghe được {listen}: {e}");
        std::process::exit(1);
    });
    tracing::info!("backend lắng nghe {listen}");
    axum::serve(listener, router(state)).await.expect("serve");
}
