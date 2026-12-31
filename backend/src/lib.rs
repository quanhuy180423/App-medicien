mod config;
mod email;
mod error;
mod jwks;
mod mail;
mod social;
mod sync;

use std::sync::Arc;
use std::time::Duration;

use axum::body::Bytes;
use axum::extract::rejection::BytesRejection;
use axum::extract::{DefaultBodyLimit, Request, State};
use axum::http::{HeaderMap, header};
use axum::middleware::{self, Next};
use axum::response::Response;
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use mongodb::bson::{Document, doc, oid::ObjectId, DateTime};
use mongodb::options::{ClientOptions, IndexOptions, ReturnDocument};
use mongodb::{Client, Database, IndexModel};
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tokio::sync::OnceCell;

use jwks::{JwksVerifier, VerifyError};
pub use config::{APPLE_JWKS_URL, Config, GOOGLE_JWKS_URL, SmtpConfig, SmtpTls};
pub use mail::{Mail, MailError, Mailer};
pub use social::purge_orphans;
use error::{ApiError, is_duplicate_key};

pub struct AppState {
    cfg: Config,
    db: Database,
    apple: JwksVerifier,
    /// Chỉ có khi đã đặt Google client ID.
    google: Option<JwksVerifier>,
    mailer: Arc<dyn Mailer>,
    indexes: OnceCell<()>,
    /// Khoá đẩy theo tài khoản: cấp con trỏ và ghi theo đúng thứ tự để lần kéo không bao giờ bỏ sót.
    // ponytail: khoá trong tiến trình nên chỉ đúng với một bản backend chạy; nhiều bản thì cần khoá phân tán.
    push_locks: std::sync::Mutex<std::collections::HashMap<String, Arc<tokio::sync::Mutex<()>>>>,
    /// Các lần xin mã theo IP trong một giờ qua. IP chỉ nằm trong bộ nhớ, không ghi xuống DB hay log.
    // ponytail: khởi động lại là đếm lại từ đầu; cần chặt hơn thì chuyển vào MongoDB.
    otp_ips: std::sync::Mutex<std::collections::HashMap<std::net::IpAddr, Vec<i64>>>,
}

impl AppState {
    /// Khoá tuần tự theo khoá chuỗi (account id, "otp:<băm>", "links").
    pub(crate) async fn lock(&self, key: &str) -> tokio::sync::OwnedMutexGuard<()> {
        let m = {
            let mut locks = self.push_locks.lock().unwrap();
            // Bỏ khoá không còn ai giữ hay chờ, để khoá lạ (email bất kỳ) không tích lại mãi.
            locks.retain(|_, m| Arc::strong_count(m) > 1);
            locks.entry(key.to_owned()).or_default().clone()
        };
        m.lock_owned().await
    }
}

pub(crate) async fn account_of_id(db: &Database, id: &str) -> Result<Option<Document>, ApiError> {
    let Ok(oid) = ObjectId::parse_str(id) else { return Ok(None) };
    Ok(db.collection::<Document>("accounts").find_one(doc! {"_id": oid}).await?)
}

/// Token còn hạn nhưng tài khoản đã bị xoá thì coi như không có phiên. Gọi SAU khi giữ khoá để không ghi dữ liệu mồ côi.
pub(crate) async fn require_account(db: &Database, id: &str) -> Result<Document, ApiError> {
    account_of_id(db, id).await?.ok_or(ApiError::Unauthorized)
}

pub async fn build_state(cfg: Config) -> Result<Arc<AppState>, String> {
    let mailer: Arc<dyn Mailer> = match &cfg.smtp {
        Some(c) => Arc::new(mail::SmtpMailer::new(c)?),
        None => Arc::new(mail::NoMailer),
    };
    build_state_with_mailer(cfg, mailer).await
}

/// Test (và mã nhúng) đưa bộ gửi thư riêng vào thay vì SMTP.
pub async fn build_state_with_mailer(cfg: Config, mailer: Arc<dyn Mailer>) -> Result<Arc<AppState>, String> {
    let mut opts = ClientOptions::parse(&cfg.mongo_uri).await.map_err(|e| format!("MONGODB_URI không hợp lệ: {e}"))?;
    // Chọn máy chủ ngắn để /health và các endpoint cần DB trả 503 nhanh khi Mongo dừng.
    opts.server_selection_timeout = Some(Duration::from_secs(2));
    opts.heartbeat_freq = Some(Duration::from_millis(500));
    let client = Client::with_options(opts).map_err(|e| e.to_string())?;
    Ok(Arc::new(AppState {
        db: client.database(&cfg.mongo_db),
        apple: JwksVerifier::new(cfg.jwks_url.clone(), &["https://appleid.apple.com"], &cfg.bundle_id),
        google: cfg
            .google_client_id
            .as_deref()
            .map(|id| JwksVerifier::new(cfg.google_jwks_url.clone(), &["https://accounts.google.com", "accounts.google.com"], id)),
        mailer,
        indexes: OnceCell::new(),
        push_locks: Default::default(),
        otp_ips: Default::default(),
        cfg,
    }))
}

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/health", get(health))
        .route("/v1/auth/apple", post(login))
        .route("/v1/auth/google", post(login_google))
        .route("/v1/auth/email/request", post(email::request))
        .route("/v1/auth/email/verify", post(email::verify))
        .route("/v1/auth/logout", post(logout))
        .route("/v1/me", get(me).delete(social::delete_account))
        .route("/v1/invites", post(social::create_invite))
        .route("/v1/invites/redeem", post(social::redeem_invite))
        .route("/v1/links", get(social::list_links))
        .route("/v1/links/{id}", delete(social::unlink))
        .route("/v1/links/{id}/data", get(social::view))
        .route("/v1/sync/checkpoint", post(sync::checkpoint))
        .route("/v1/sync/push", post(sync::push).layer(DefaultBodyLimit::max(sync::MAX_PUSH_BYTES)))
        .route("/v1/sync/pull", get(sync::pull))
        .route("/v1/records/{kind}/{id}", get(sync::get_record))
        .fallback(|| async { ApiError::NotFound })
        .layer(middleware::from_fn(log_request))
        .with_state(state)
}

// Chỉ ghi phương thức, đường dẫn, mã trạng thái: không bao giờ ghi thân/header (token, dữ liệu).
async fn log_request(req: Request, next: Next) -> Response {
    let (method, path) = (req.method().clone(), req.uri().path().to_owned());
    let resp = next.run(req).await;
    tracing::info!("{method} {path} -> {}", resp.status().as_u16());
    resp
}

pub(crate) fn sha256_hex(s: &str) -> String {
    Sha256::digest(s.as_bytes()).iter().map(|b| format!("{b:02x}")).collect()
}

fn rfc3339(d: DateTime) -> String {
    d.try_to_rfc3339_string().unwrap_or_default()
}

async fn health(State(s): State<Arc<AppState>>) -> Result<Json<Value>, ApiError> {
    s.db.run_command(doc! {"ping": 1}).await?;
    Ok(Json(json!({"status": "ok"})))
}

#[derive(Deserialize)]
struct LoginReq {
    identity_token: String,
    nonce: String,
}

fn parse_login(body: Result<Bytes, BytesRejection>) -> Result<LoginReq, ApiError> {
    let body = body.map_err(|r| {
        if r.status() == axum::http::StatusCode::PAYLOAD_TOO_LARGE { ApiError::PayloadTooLarge } else { ApiError::InvalidRequest("Không đọc được thân yêu cầu.") }
    })?;
    let req: LoginReq = serde_json::from_slice(&body).map_err(|_| ApiError::InvalidRequest("Thân phải là JSON có identity_token và nonce."))?;
    if req.nonce.is_empty() || req.identity_token.split('.').count() != 3 {
        return Err(ApiError::InvalidRequest("identity_token phải gồm 3 phần và nonce không được rỗng."));
    }
    Ok(req)
}

async fn login(State(s): State<Arc<AppState>>, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let req = parse_login(body)?;
    token_login(&s, &s.apple, "apple", req, ApiError::AppleKeysUnavailable).await
}

/// Cùng dạng thân và phản hồi như Apple; thân sai kiểm trước, rồi mới đến thiếu cấu hình (AC-67, 68).
async fn login_google(State(s): State<Arc<AppState>>, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let req = parse_login(body)?;
    let g = s.google.as_ref().ok_or(ApiError::GoogleUnavailable)?;
    token_login(&s, g, "google", req, ApiError::GoogleUnavailable).await
}

/// Xác minh ID token (chữ ký, iss, aud, exp), nonce, dùng một lần, rồi cấp phiên cho (provider, sub).
async fn token_login(s: &AppState, verifier: &JwksVerifier, provider: &str, req: LoginReq, unavailable: ApiError) -> Result<Json<Value>, ApiError> {
    let v = verifier.verify(&req.identity_token).await.map_err(|e| match e {
        VerifyError::Invalid => ApiError::InvalidToken,
        VerifyError::KeysUnavailable => unavailable,
    })?;
    if v.sub.is_empty() || v.nonce.as_deref() != Some(req.nonce.as_str()) {
        return Err(ApiError::InvalidToken);
    }

    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;

    // Mỗi identity token dùng một lần: _id = băm token, trùng thì đã dùng rồi.
    let used = s.db.collection::<Document>("used_tokens");
    let purge_at = DateTime::from_millis(v.exp as i64 * 1000);
    match used.insert_one(doc! {"_id": sha256_hex(&req.identity_token), "purge_at": purge_at}).await {
        Err(e) if is_duplicate_key(&e) => return Err(ApiError::InvalidToken),
        r => {
            r?;
        }
    }

    start_session(s, provider, &v.sub).await
}

/// Đăng nhập (mọi nhà cung cấp): tìm/tạo tài khoản rồi cấp phiên trong khoá tài khoản, để không cấp phiên cho
/// tài khoản vừa bị xoá (khi đó tạo tài khoản mới).
pub(crate) async fn start_session(s: &AppState, provider: &str, ident: &str) -> Result<Json<Value>, ApiError> {
    loop {
        let account_id = upsert_account(&s.db, provider, ident).await?;
        let _guard = s.lock(&account_id).await;
        if account_of_id(&s.db, &account_id).await?.is_some() {
            return issue_session(s, account_id).await;
        }
    }
}

async fn issue_session(s: &AppState, account_id: String) -> Result<Json<Value>, ApiError> {
    let token = rand::random::<[u8; 32]>().iter().map(|b| format!("{b:02x}")).collect::<String>();
    let expires_at = DateTime::from_millis(DateTime::now().timestamp_millis() + s.cfg.session_ttl.as_millis() as i64);
    let purge_at = DateTime::from_millis(expires_at.timestamp_millis() + 30 * 24 * 3600 * 1000);
    s.db.collection::<Document>("sessions")
        .insert_one(doc! {"_id": sha256_hex(&token), "account_id": &account_id, "expires_at": expires_at, "purge_at": purge_at})
        .await?;
    Ok(Json(json!({"session_token": token, "account_id": account_id, "expires_at": rfc3339(expires_at)})))
}

/// Tài khoản theo cặp (nhà cung cấp, định danh), không bao giờ gộp giữa các nhà cung cấp (AC-69).
async fn upsert_account(db: &Database, provider: &str, ident: &str) -> Result<String, ApiError> {
    let accounts = db.collection::<Document>("accounts");
    let mut attempt = 0;
    loop {
        let r = accounts
            .find_one_and_update(doc! {"provider": provider, "ident": ident}, doc! {"$setOnInsert": {"created_at": DateTime::now()}})
            .upsert(true)
            .return_document(ReturnDocument::After)
            .await;
        match r {
            Ok(Some(d)) => return Ok(d.get_object_id("_id").map(ObjectId::to_hex).unwrap_or_default()),
            // Hai đăng nhập đầu tiên cùng lúc có thể đua nhau upsert: thử lại một lần.
            Err(e) if is_duplicate_key(&e) && attempt == 0 => attempt += 1,
            Err(e) => return Err(e.into()),
            Ok(None) => return Err(ApiError::DbUnavailable),
        }
    }
}

async fn ensure_indexes(db: &Database) -> Result<(), mongodb::error::Error> {
    let unique = IndexOptions::builder().unique(true).build();
    let ttl = IndexOptions::builder().expire_after(Duration::ZERO).build();
    let idx = |field: &str, opts| IndexModel::builder().keys(doc! {field: 1}).options(opts).build();
    // Di chuyển GĐ1/2 -> GĐ3: tài khoản Apple cũ ({apple_sub}) thành (provider "apple", ident = sub), giữ nguyên _id
    // nên account id và dữ liệu đồng bộ không đổi. Chạy lại nhiều lần vô hại.
    let accounts = db.collection::<Document>("accounts");
    accounts
        .update_many(
            doc! {"provider": {"$exists": false}, "apple_sub": {"$exists": true}},
            vec![doc! {"$set": {"provider": "apple", "ident": "$apple_sub"}}],
        )
        .await?;
    // Chỉ mục duy nhất cũ theo apple_sub sẽ chặn tài khoản không-Apple (thiếu trường): bỏ đi, lỗi "không có" thì bỏ qua.
    let _ = accounts.drop_index("apple_sub_1").await;
    accounts
        .create_index(IndexModel::builder().keys(doc! {"provider": 1, "ident": 1}).options(unique.clone()).build())
        .await?;
    db.collection::<Document>("otps").create_index(idx("purge_at", ttl.clone())).await?;
    db.collection::<Document>("sessions").create_index(idx("purge_at", ttl.clone())).await?;
    db.collection::<Document>("used_tokens").create_index(idx("purge_at", ttl.clone())).await?;
    social::ensure_indexes(db, unique.clone(), ttl).await?;
    let records = db.collection::<Document>("records");
    records.create_index(IndexModel::builder().keys(doc! {"account_id": 1, "kind": 1, "id": 1}).options(unique).build()).await?;
    records.create_index(IndexModel::builder().keys(doc! {"account_id": 1, "seq": 1}).build()).await?;
    Ok(())
}

/// Trả (băm token, bản ghi phiên) nếu token phiên hợp lệ và còn hạn.
pub(crate) async fn authenticate(s: &AppState, headers: &HeaderMap) -> Result<(String, Document), ApiError> {
    let token = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .filter(|t| !t.is_empty())
        .ok_or(ApiError::Unauthorized)?;
    let hash = sha256_hex(token);
    let session = s.db.collection::<Document>("sessions").find_one(doc! {"_id": &hash}).await?.ok_or(ApiError::Unauthorized)?;
    let expires_at = session.get_datetime("expires_at").map_err(|_| ApiError::Unauthorized)?;
    if expires_at.timestamp_millis() <= DateTime::now().timestamp_millis() {
        return Err(ApiError::SessionExpired);
    }
    Ok((hash, session))
}

async fn me(State(s): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<Value>, ApiError> {
    let (_, session) = authenticate(&s, &headers).await?;
    Ok(Json(json!({
        "account_id": session.get_str("account_id").unwrap_or_default(),
        "expires_at": rfc3339(*session.get_datetime("expires_at").map_err(|_| ApiError::Unauthorized)?),
    })))
}

async fn logout(State(s): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<Value>, ApiError> {
    let (hash, _) = authenticate(&s, &headers).await?;
    s.db.collection::<Document>("sessions").delete_one(doc! {"_id": hash}).await?;
    Ok(Json(json!({"status": "ok"})))
}
