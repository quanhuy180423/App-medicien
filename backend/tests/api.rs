//! Test tự chứa: khoá ký thử + máy chủ JWKS giả ở localhost, không gọi Apple/Internet.
//! Cần MongoDB (`docker compose up -d` trong backend/); thiếu thì test fail ngay với thông báo rõ.
use std::io::Write;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use axum::Router;
use axum::extract::State;
use axum::http::StatusCode;
use axum::routing::get;
use jsonwebtoken::{Algorithm, EncodingKey, Header, encode};
use medicine_backend::{APPLE_JWKS_URL, AppState, Config, GOOGLE_JWKS_URL, Mail, MailError, Mailer, build_state_with_mailer, router};
use mongodb::bson::doc;
use serde_json::{Value, json};
use tokio::io::copy_bidirectional;
use tokio::net::{TcpListener, TcpStream};
use tokio::task::{JoinHandle, JoinSet};

const BUNDLE: &str = "huytrinh.Medicine";
const GCID: &str = "test-client.apps.googleusercontent.com";
const K1: (&str, &str, &str) = ("k1", include_str!("keys/k1.pem"), include_str!("keys/k1.n"));
const K2: (&str, &str, &str) = ("k2", include_str!("keys/k2.pem"), include_str!("keys/k2.n"));
const EVIL_PEM: &str = include_str!("keys/evil.pem");

fn mongo_uri() -> String {
    std::env::var("MONGODB_URI").unwrap_or_else(|_| "mongodb://127.0.0.1:27018".into())
}

/// AC-1: Mongo chưa chạy thì fail trong vài giây, không im lặng bỏ qua.
async fn require_mongo() {
    let mut o = mongodb::options::ClientOptions::parse(mongo_uri()).await.unwrap();
    o.server_selection_timeout = Some(Duration::from_secs(3));
    let c = mongodb::Client::with_options(o).unwrap();
    if c.database("admin").run_command(doc! {"ping": 1}).await.is_err() {
        panic!("MongoDB chưa chạy ({}): hãy chạy `docker compose up -d` trong backend/ rồi chạy lại `cargo test`.", mongo_uri());
    }
}

// ---- bắt log để kiểm AC-10 ----
#[derive(Clone)]
struct LogBuf(Arc<Mutex<Vec<u8>>>);
impl Write for LogBuf {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> {
        self.0.lock().unwrap().extend_from_slice(b);
        Ok(b.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}
static LOGS: OnceLock<LogBuf> = OnceLock::new();
fn logs() -> String {
    String::from_utf8_lossy(&LOGS.get().unwrap().0.lock().unwrap()).into_owned()
}
fn init_logs() {
    LOGS.get_or_init(|| {
        let buf = LogBuf(Arc::default());
        let b = buf.clone();
        let _ = tracing::subscriber::set_global_default(tracing_subscriber::fmt().with_ansi(false).with_writer(move || b.clone()).finish());
        buf
    });
}

// ---- JWKS giả ----
struct Jwks {
    keys: Mutex<Vec<(&'static str, &'static str)>>,
    fail: AtomicBool,
    hits: AtomicUsize,
}
async fn jwks_handler(State(j): State<Arc<Jwks>>) -> Result<axum::Json<Value>, StatusCode> {
    j.hits.fetch_add(1, Ordering::SeqCst);
    if j.fail.load(Ordering::SeqCst) {
        return Err(StatusCode::SERVICE_UNAVAILABLE);
    }
    let keys: Vec<Value> = j.keys.lock().unwrap().iter().map(|(kid, n)| json!({"kty":"RSA","kid":kid,"use":"sig","alg":"RS256","n":n,"e":"AQAB"})).collect();
    Ok(axum::Json(json!({"keys": keys})))
}
async fn spawn_jwks(initial: Vec<(&'static str, &'static str)>) -> (Arc<Jwks>, String) {
    let j = Arc::new(Jwks { keys: Mutex::new(initial), fail: AtomicBool::new(false), hits: AtomicUsize::new(0) });
    let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}/keys", l.local_addr().unwrap());
    tokio::spawn(axum::serve(l, Router::new().route("/keys", get(jwks_handler)).with_state(j.clone())).into_future());
    (j, url)
}

// ---- proxy TCP để "dừng/bật" Mongo (AC-2) ----
struct Proxy {
    port: u16,
    target: String,
    task: Option<JoinHandle<()>>,
}
impl Proxy {
    async fn start(target: String) -> Proxy {
        let mut p = Proxy { port: 0, target, task: None };
        p.listen("127.0.0.1:0").await;
        p
    }
    async fn listen(&mut self, addr: &str) {
        let l = TcpListener::bind(addr).await.unwrap();
        self.port = l.local_addr().unwrap().port();
        let target = self.target.clone();
        self.task = Some(tokio::spawn(async move {
            let mut conns = JoinSet::new(); // bị huỷ cùng tác vụ chính
            while let Ok((mut c, _)) = l.accept().await {
                let t = target.clone();
                conns.spawn(async move {
                    if let Ok(mut u) = TcpStream::connect(t).await {
                        let _ = copy_bidirectional(&mut c, &mut u).await;
                    }
                });
            }
        }));
    }
    async fn stop(&mut self) {
        if let Some(h) = self.task.take() {
            h.abort();
            let _ = h.await;
        }
    }
    async fn resume(&mut self) {
        let addr = format!("127.0.0.1:{}", self.port);
        self.listen(&addr).await;
    }
}

// ---- môi trường test ----
static COUNTER: AtomicUsize = AtomicUsize::new(0);
fn uniq() -> String {
    let n = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    format!("{n}_{}", COUNTER.fetch_add(1, Ordering::SeqCst))
}
fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs()
}

/// Bộ gửi thư giả trong tiến trình: ghi lại thư, có công tắc làm hỏng (AC-65, 70).
#[derive(Default)]
struct FakeMailer {
    sent: Mutex<Vec<(String, String, String)>>,
    fail: AtomicBool,
}
impl Mailer for FakeMailer {
    fn send<'a>(&'a self, m: Mail) -> std::pin::Pin<Box<dyn std::future::Future<Output = Result<(), MailError>> + Send + 'a>> {
        Box::pin(async move {
            if self.fail.load(Ordering::SeqCst) {
                return Err(MailError);
            }
            self.sent.lock().unwrap().push((m.to, m.subject, m.body));
            Ok(())
        })
    }
}

struct Env {
    mailer: Arc<FakeMailer>,
    base: String,
    jwks: Arc<Jwks>,
    gjwks: Arc<Jwks>,
    http: reqwest::Client,
    db: String,
    state: Arc<AppState>,
}

impl Env {
    async fn start() -> Env {
        Self::start_with(&mongo_uri(), Duration::from_secs(3600)).await
    }
    async fn start_with(uri: &str, ttl: Duration) -> Env {
        Self::start_cfg(uri, |c| c.session_ttl = ttl).await
    }
    async fn start_cfg(uri: &str, tweak: impl FnOnce(&mut Config)) -> Env {
        init_logs();
        require_mongo().await;
        let (jwks, url) = spawn_jwks(vec![(K1.0, K1.2)]).await;
        let (gjwks, gurl) = spawn_jwks(vec![(K1.0, K1.2)]).await;
        let db = format!("test_{}", uniq());
        let mut cfg = Config {
            listen: "127.0.0.1:0".parse().unwrap(),
            mongo_uri: uri.into(),
            mongo_db: db.clone(),
            jwks_url: url,
            google_client_id: Some(GCID.into()),
            google_jwks_url: gurl,
            bundle_id: BUNDLE.into(),
            session_ttl: Duration::from_secs(3600),
            ..Config::from_lookup(|_| None).unwrap()
        };
        tweak(&mut cfg);
        let db = cfg.mongo_db.clone();
        let mailer = Arc::new(FakeMailer::default());
        let state = build_state_with_mailer(cfg, mailer.clone()).await.unwrap();
        let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base = format!("http://{}", l.local_addr().unwrap());
        tokio::spawn(axum::serve(l, router(state.clone())).into_future());
        Env { mailer, base, jwks, gjwks, http: reqwest::Client::new(), db, state }
    }

    async fn cleanup(self) {
        let c = mongodb::Client::with_uri_str(mongo_uri()).await.unwrap();
        let _ = c.database(&self.db).drop().await;
    }

    async fn call(&self, req: reqwest::RequestBuilder) -> (u16, Value) {
        let r = req.send().await.unwrap();
        let status = r.status().as_u16();
        let text = r.text().await.unwrap();
        (status, serde_json::from_str(&text).unwrap_or_else(|_| panic!("thân không phải JSON: {text}")))
    }
    async fn raw_login(&self, body: &str) -> (u16, Value) {
        self.call(self.http.post(format!("{}/v1/auth/apple", self.base)).body(body.to_string())).await
    }
    async fn login(&self, token: &str, nonce: &str) -> (u16, Value) {
        self.raw_login(&json!({"identity_token": token, "nonce": nonce}).to_string()).await
    }
    async fn login_sub(&self, sub: &str) -> (String, String) {
        let nonce = uniq();
        let (s, v) = self.login(&sign(K1.0, K1.1, &claims(sub, Some(&nonce))), &nonce).await;
        assert_eq!(s, 200, "{v}");
        (v["session_token"].as_str().unwrap().into(), v["account_id"].as_str().unwrap().into())
    }
    async fn get_with(&self, path: &str, token: Option<&str>, post: bool) -> (u16, Value) {
        let url = format!("{}{path}", self.base);
        let mut r = if post { self.http.post(url) } else { self.http.get(url) };
        if let Some(t) = token {
            r = r.bearer_auth(t);
        }
        self.call(r).await
    }
    async fn me(&self, token: &str) -> (u16, Value) {
        self.get_with("/v1/me", Some(token), false).await
    }
    async fn logout(&self, token: &str) -> (u16, Value) {
        self.get_with("/v1/auth/logout", Some(token), true).await
    }
}

fn claims(sub: &str, nonce: Option<&str>) -> Value {
    let mut c = json!({"iss": "https://appleid.apple.com", "aud": BUNDLE, "exp": now() + 600, "sub": sub});
    if let Some(n) = nonce {
        c["nonce"] = json!(n);
    }
    c
}
fn sign(kid: &str, pem: &str, claims: &Value) -> String {
    let mut h = Header::new(Algorithm::RS256);
    h.kid = Some(kid.into());
    encode(&h, claims, &EncodingKey::from_rsa_pem(pem.as_bytes()).unwrap()).unwrap()
}

#[track_caller]
fn assert_err(r: &(u16, Value), status: u16, code: &str) {
    assert_eq!(r.0, status, "{}", r.1);
    assert_eq!(r.1["error"]["code"], code, "{}", r.1);
    assert!(r.1["error"]["message"].is_string());
    assert_eq!(r.1.as_object().unwrap().len(), 1, "thân lỗi chỉ có khoá error");
}

// ===== AC-2 =====
#[tokio::test]
async fn health_ok_then_503_when_mongo_down_then_recovers() {
    require_mongo().await;
    let target = mongo_uri().trim_start_matches("mongodb://").to_string();
    let mut proxy = Proxy::start(target).await;
    let uri = format!("mongodb://127.0.0.1:{}/?directConnection=true", proxy.port);
    let env = Env::start_with(&uri, Duration::from_secs(3600)).await;

    let (s, _) = env.call(env.http.get(format!("{}/health", env.base))).await;
    assert_eq!(s, 200);
    let (token, account) = env.login_sub("health-user").await;
    // token Apple dùng thử khi Mongo dừng: phải 503 và không bị "tiêu" mất.
    let nonce = uniq();
    let idt = sign(K1.0, K1.1, &claims("health-user2", Some(&nonce)));

    proxy.stop().await;
    for _ in 0..3 {
        assert_err(&env.call(env.http.get(format!("{}/health", env.base))).await, 503, "db_unavailable");
    }
    assert_err(&env.me(&token).await, 503, "db_unavailable"); // token đúng nhưng DB dừng: không phải 401
    assert_err(&env.logout(&token).await, 503, "db_unavailable");
    assert_err(&env.login(&idt, &nonce).await, 503, "db_unavailable");
    assert_err(&env.raw_login("{hỏng").await, 400, "invalid_request"); // thân sai vẫn 400

    proxy.resume().await;
    let mut ok = false;
    for _ in 0..30 {
        if env.call(env.http.get(format!("{}/health", env.base))).await.0 == 200 {
            ok = true;
            break;
        }
        tokio::time::sleep(Duration::from_millis(500)).await;
    }
    assert!(ok, "health không phục hồi sau khi bật lại Mongo");
    // Không thu hồi phiên, không lưu gì khi DB dừng: phiên cũ còn dùng được, identity token chưa bị tiêu.
    let (s, me) = env.me(&token).await;
    assert_eq!((s, me["account_id"].as_str().unwrap()), (200, account.as_str()));
    assert_eq!(env.login(&idt, &nonce).await.0, 200);
    env.cleanup().await;
}

// ===== AC-3 =====
#[tokio::test]
async fn login_ok_same_sub_same_account_and_me() {
    let env = Env::start().await;
    let nonce = uniq();
    let (s, v) = env.login(&sign(K1.0, K1.1, &claims("sub-A", Some(&nonce))), &nonce).await;
    assert_eq!(s, 200, "{v}");
    assert!(v["session_token"].as_str().unwrap().len() >= 32);
    assert!(v["expires_at"].as_str().unwrap().ends_with('Z'));
    let (ta1, a1) = (v["session_token"].as_str().unwrap().to_string(), v["account_id"].as_str().unwrap().to_string());
    let (ta2, a2) = env.login_sub("sub-A").await;
    let (tb, b) = env.login_sub("sub-B").await;
    assert_eq!(a1, a2);
    assert_ne!(a1, b);
    assert_ne!(ta1, ta2);
    for (t, acc) in [(&ta1, &a1), (&ta2, &a1), (&tb, &b)] {
        let (s, me) = env.me(t).await;
        assert_eq!((s, me["account_id"].as_str().unwrap()), (200, acc.as_str()));
        assert!(!me.to_string().contains("sub-"), "không lộ sub");
    }
    env.cleanup().await;
}

// ===== AC-4 =====
#[tokio::test]
async fn login_bad_requests_are_400() {
    let env = Env::start().await;
    for body in ["", "{hỏng", "{}", r#"{"nonce":"n"}"#, r#"{"identity_token":"a.b.c"}"#, r#"{"identity_token":123,"nonce":"n"}"#,
        r#"{"identity_token":"abc","nonce":"n"}"#, r#"{"identity_token":"a.b","nonce":"n"}"#, r#"{"identity_token":"a.b.c.d","nonce":"n"}"#,
        r#"{"identity_token":"","nonce":"n"}"#, r#"{"identity_token":"a.b.c","nonce":""}"#] {
        assert_err(&env.raw_login(body).await, 400, "invalid_request");
    }
    env.cleanup().await;
}

#[tokio::test]
async fn login_bad_tokens_are_401_invalid_token() {
    let env = Env::start().await;
    let n = "nonce-1";
    let good = |f: &dyn Fn(&mut Value)| {
        let mut c = claims("sub-x", Some(n));
        f(&mut c);
        sign(K1.0, K1.1, &c)
    };
    let cases: Vec<(&str, String, &str)> = vec![
        ("rác a.b.c", "a.b.c".into(), n),
        ("sai chữ ký", sign(K1.0, EVIL_PEM, &claims("sub-x", Some(n))), n),
        ("sai aud", good(&|c| c["aud"] = json!("khac.bundle")), n),
        ("sai iss", good(&|c| c["iss"] = json!("https://evil.example")), n),
        ("hết hạn", good(&|c| c["exp"] = json!(now() - 10)), n),
        ("thiếu sub", good(&|c| { c.as_object_mut().unwrap().remove("sub"); }), n),
        ("sub rỗng", good(&|c| c["sub"] = json!("")), n),
        ("thiếu nonce trong token", good(&|c| { c.as_object_mut().unwrap().remove("nonce"); }), n),
        ("nonce lệch", good(&|_| {}), "nonce-khac"),
    ];
    for (name, token, nonce) in cases {
        let r = env.login(&token, nonce).await;
        assert_eq!((r.0, r.1["error"]["code"].as_str()), (401, Some("invalid_token")), "{name}: {}", r.1);
        assert!(r.1.get("session_token").is_none());
    }
    // Không có phiên nào được cấp: token hợp lệ đầu tiên vẫn đăng nhập được (chưa bị tiêu).
    assert_eq!(env.login(&good(&|_| {}), n).await.0, 200);
    env.cleanup().await;
}

// ===== AC-5 =====
#[tokio::test]
async fn protected_endpoints_without_valid_token_are_401_unauthorized() {
    let env = Env::start().await;
    let (token, account) = env.login_sub("sub-5").await;
    let mut tampered = token.clone();
    tampered.pop();
    tampered.push(if token.ends_with('0') { '1' } else { '0' });
    for post in [false, true] {
        let path = if post { "/v1/auth/logout" } else { "/v1/me" };
        for t in [None, Some(""), Some("abc"), Some(tampered.as_str())] {
            let r = env.get_with(path, t, post).await;
            assert_err(&r, 401, "unauthorized");
            assert!(!r.1.to_string().contains(&account));
        }
    }
    let r = env.call(env.http.get(format!("{}/v1/me", env.base)).header("authorization", format!("Basic {token}"))).await;
    assert_err(&r, 401, "unauthorized");
    assert_eq!(env.me(&token).await.0, 200); // token thật không bị ảnh hưởng
    env.cleanup().await;
}

// ===== AC-6 =====
#[tokio::test]
async fn session_expires_after_ttl() {
    let env = Env::start_with(&mongo_uri(), Duration::from_secs(2)).await;
    let (token, _) = env.login_sub("sub-6").await;
    assert_eq!(env.me(&token).await.0, 200);
    tokio::time::sleep(Duration::from_millis(2600)).await;
    assert_err(&env.me(&token).await, 401, "session_expired");
    assert_err(&env.logout(&token).await, 401, "session_expired");
    env.cleanup().await;
}

// ===== AC-7 =====
#[tokio::test]
async fn logout_revokes_only_that_session() {
    let env = Env::start().await;
    let (t1, a1) = env.login_sub("sub-7").await;
    let (t2, a2) = env.login_sub("sub-7").await;
    assert_eq!(a1, a2);
    assert_eq!(env.logout(&t1).await.0, 200);
    assert_err(&env.me(&t1).await, 401, "unauthorized");
    assert_err(&env.logout(&t1).await, 401, "unauthorized");
    assert_eq!(env.me(&t2).await.0, 200);
    env.cleanup().await;
}

// ===== AC-46 =====
#[tokio::test]
async fn identity_token_is_single_use() {
    let env = Env::start().await;
    let nonce = uniq();
    let tok = sign(K1.0, K1.1, &claims("sub-46", Some(&nonce)));
    let first = env.login(&tok, &nonce).await;
    assert_eq!(first.0, 200);
    assert_err(&env.login(&tok, &nonce).await, 401, "invalid_token");
    let (_, again) = env.login_sub("sub-46").await; // token mới (nonce mới), cùng sub
    assert_eq!(again, first.1["account_id"].as_str().unwrap());
    env.cleanup().await;
}

// ===== AC-47 =====
#[tokio::test]
async fn jwks_cache_reload_rotation_and_outage() {
    let env = Env::start().await;
    let hits = || env.jwks.hits.load(Ordering::SeqCst);
    assert_eq!(hits(), 0);
    env.login_sub("sub-47").await; // lần đầu: tải JWKS
    assert_eq!(hits(), 1);
    env.login_sub("sub-47").await; // kid đã biết: dùng đệm
    assert_eq!(hits(), 1);

    // kid lạ: tải lại đúng một lần rồi 401.
    let n = uniq();
    let unknown = sign("khong-co", EVIL_PEM, &claims("sub-47", Some(&n)));
    assert_err(&env.login(&unknown, &n).await, 401, "invalid_token");
    assert_eq!(hits(), 2);

    // mất Internet nhưng kid đã biết vẫn đăng nhập được.
    env.jwks.fail.store(true, Ordering::SeqCst);
    env.login_sub("sub-47").await;
    // kid lạ lúc JWKS hỏng: không kết luận được => 503, không phải 401.
    assert_err(&env.login(&unknown, &n).await, 503, "apple_keys_unavailable");
    env.jwks.fail.store(false, Ordering::SeqCst);

    // Apple xoay khoá: kid mới đăng nhập được mà không restart.
    *env.jwks.keys.lock().unwrap() = vec![(K2.0, K2.2)];
    let n = uniq();
    assert_eq!(env.login(&sign(K2.0, K2.1, &claims("sub-47", Some(&n))), &n).await.0, 200);
    env.cleanup().await;
}

#[tokio::test]
async fn jwks_unavailable_without_cache_is_503_and_does_not_consume_token() {
    let env = Env::start().await;
    env.jwks.fail.store(true, Ordering::SeqCst);
    let n = uniq();
    let tok = sign(K1.0, K1.1, &claims("sub-47b", Some(&n)));
    let r = env.login(&tok, &n).await;
    assert_err(&r, 503, "apple_keys_unavailable");
    assert!(r.1.get("session_token").is_none());
    env.jwks.fail.store(false, Ordering::SeqCst);
    assert_eq!(env.login(&tok, &n).await.0, 200);
    env.cleanup().await;
}

// ===== AC-54 + AC-10 (cấu hình) =====
fn cfg_of(pairs: &[(&str, &str)]) -> Result<Config, String> {
    let m: Vec<(String, String)> = pairs.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect();
    Config::from_lookup(move |k| m.iter().find(|(n, _)| n == k).map(|(_, v)| v.clone()))
}

#[test]
fn config_jwks_override_only_in_dev() {
    const O: (&str, &str) = ("APPLE_JWKS_URL", "http://127.0.0.1:9/keys");
    assert_eq!(cfg_of(&[("APP_ENV", "dev"), O]).unwrap().jwks_url, O.1);
    assert!(cfg_of(&[O]).unwrap_err().contains("APPLE_JWKS_URL"));
    assert!(cfg_of(&[("APP_ENV", "prod"), O]).unwrap_err().contains("APPLE_JWKS_URL"));
    assert!(cfg_of(&[("APP_ENV", "production"), O]).is_err());
    assert_eq!(cfg_of(&[("APP_ENV", "dev")]).unwrap().jwks_url, APPLE_JWKS_URL);
    assert_eq!(cfg_of(&[]).unwrap().jwks_url, "https://appleid.apple.com/auth/keys");
}

#[test]
fn config_defaults_and_validation() {
    let c = cfg_of(&[]).unwrap();
    assert_eq!(c.listen.ip().to_string(), "127.0.0.1"); // AC-10: chỉ lắng nghe localhost
    assert_eq!(c.session_ttl, Duration::from_secs(30 * 24 * 3600)); // AC-6: mặc định 30 ngày
    assert_eq!(cfg_of(&[("SESSION_TTL_SECONDS", "5")]).unwrap().session_ttl, Duration::from_secs(5));
    for bad in ["0", "-1", "abc"] {
        assert!(cfg_of(&[("SESSION_TTL_SECONDS", bad)]).is_err());
    }
    assert!(cfg_of(&[("LISTEN_ADDR", "khong-phai-dia-chi")]).is_err());
}

// ===== AC-10 (log) =====
#[tokio::test]
async fn logs_do_not_contain_tokens_or_identifiers() {
    let env = Env::start().await;
    let n = uniq();
    let idt = sign(K1.0, K1.1, &claims("sub-secret-10", Some(&n)));
    let (_, v) = env.login(&idt, &n).await;
    let session = v["session_token"].as_str().unwrap().to_string();
    let account = v["account_id"].as_str().unwrap().to_string();
    let bad = sign(K1.0, EVIL_PEM, &claims("sub-secret-10", Some(&n)));
    let _ = env.login(&bad, &n).await;
    let _ = env.login(&idt, &n).await; // phát lại
    let _ = env.me(&session).await;
    let _ = env.logout(&session).await;
    let _ = env.me(&session).await;
    let log = logs();
    assert!(log.contains("/v1/auth/apple"), "log phải có request log để phép kiểm có nghĩa");
    for secret in [idt.as_str(), bad.as_str(), n.as_str(), session.as_str(), account.as_str(), "sub-secret-10"] {
        assert!(!log.contains(secret), "log lộ: {secret}");
    }
    env.cleanup().await;
}

// ===== GĐ2: đồng bộ (AC-2, 8, 9, 11..16, 42, 48, 49, 51) =====
const MB: usize = 1024 * 1024;

impl Env {
    async fn push_raw(&self, token: &str, body: String) -> (u16, Value) {
        self.call(self.http.post(format!("{}/v1/sync/push", self.base)).bearer_auth(token).body(body)).await
    }
    async fn push(&self, token: &str, changes: &[Value]) -> (u16, Value) {
        self.push_raw(token, json!({"changes": changes}).to_string()).await
    }
    async fn pull_page(&self, token: &str, cursor: Option<&str>, limit: usize) -> (u16, Value) {
        let q = cursor.map(|c| format!("&cursor={c}")).unwrap_or_default();
        self.get_with(&format!("/v1/sync/pull?limit={limit}{q}"), Some(token), false).await
    }
    /// Kéo hết các trang từ `cursor`; trả (thay đổi, con trỏ cuối).
    async fn pull(&self, token: &str, cursor: Option<&str>) -> (Vec<Value>, String) {
        let (mut all, mut cur) = (vec![], cursor.map(String::from));
        loop {
            let (s, v) = self.pull_page(token, cur.as_deref(), 50).await;
            assert_eq!(s, 200, "{v}");
            all.extend(v["changes"].as_array().unwrap().iter().cloned());
            cur = Some(v["cursor"].as_str().unwrap().to_string());
            if !v["has_more"].as_bool().unwrap() {
                return (all, cur.unwrap());
            }
        }
    }
    async fn get_rec(&self, token: &str, kind: &str, id: &str) -> (u16, Value) {
        self.get_with(&format!("/v1/records/{kind}/{id}"), Some(token), false).await
    }
}

fn rec(kind: &str, id: &str, data: Value) -> Value {
    json!({"kind": kind, "id": id, "data": data})
}
fn tomb(kind: &str, id: &str) -> Value {
    json!({"kind": kind, "id": id, "deleted": true})
}
fn intake(id: &str, med: &str, day: &str, slot: &str) -> Value {
    rec("intake_record", id, json!({"medID": med, "dayID": day, "slotRaw": slot, "takenAt": "2026-11-18T01:00:00Z", "pills": 1}))
}
fn snooze(id: &str, day: &str, slot: &str) -> Value {
    rec("dose_snooze", id, json!({"dayID": day, "slotRaw": slot, "until": "2026-11-18T02:00:00Z"}))
}
fn med(id: &str, total: i64) -> Value {
    rec("medication", id, json!({"name": "Thuốc", "totalPills": total, "slotDoses": {"sang": 1}}))
}
fn find<'a>(all: &'a [Value], kind: &str, id: &str) -> Option<&'a Value> {
    all.iter().find(|c| c["kind"] == kind && c["id"] == id)
}
fn live_ids(all: &[Value], kind: &str) -> Vec<String> {
    let mut v: Vec<String> = all.iter().filter(|c| c["kind"] == kind && c["deleted"] == false).map(|c| c["id"].as_str().unwrap().into()).collect();
    v.sort();
    v
}

// AC-42
#[tokio::test]
async fn sync_endpoints_require_valid_session() {
    let env = Env::start().await;
    let (good, _) = env.login_sub("sync-auth").await;
    let (out, _) = env.login_sub("sync-auth").await;
    assert_eq!(env.logout(&out).await.0, 200);
    let body = json!({"changes": [med("m1", 1)]}).to_string();
    for tok in [None, Some("khong-phai-token"), Some(&format!("{good}x")[..]), Some(out.as_str())] {
        let mut r = env.http.post(format!("{}/v1/sync/push", env.base)).body(body.clone());
        if let Some(t) = tok {
            r = r.bearer_auth(t);
        }
        assert_err(&env.call(r).await, 401, "unauthorized");
        assert_err(&env.get_with("/v1/sync/pull", tok, false).await, 401, "unauthorized");
        assert_err(&env.get_with("/v1/records/medication/m1", tok, false).await, 401, "unauthorized");
    }
    // Không có gì được lưu từ các lần bị từ chối.
    assert!(env.pull(&good, None).await.0.is_empty());
    env.cleanup().await;
}

#[tokio::test]
async fn sync_endpoints_session_expired() {
    let env = Env::start_with(&mongo_uri(), Duration::from_secs(2)).await;
    let (tok, _) = env.login_sub("sync-exp").await;
    assert_eq!(env.push(&tok, &[med("m1", 1)]).await.0, 200);
    tokio::time::sleep(Duration::from_millis(2500)).await;
    assert_err(&env.push(&tok, &[med("m2", 1)]).await, 401, "session_expired");
    assert_err(&env.pull_page(&tok, None, 10).await, 401, "session_expired");
    assert_err(&env.get_rec(&tok, "medication", "m1").await, 401, "session_expired");
    let (tok2, _) = env.login_sub("sync-exp").await;
    let (all, _) = env.pull(&tok2, None).await;
    assert_eq!(live_ids(&all, "medication"), ["m1"]); // m2 bị từ chối nên không lưu
    env.cleanup().await;
}

// AC-8, AC-9
#[tokio::test]
async fn accounts_are_isolated_for_read_and_write() {
    let env = Env::start().await;
    let (a, _) = env.login_sub("iso-a").await;
    let (b, _) = env.login_sub("iso-b").await;
    let da = intake("X", "M", "2026-11-18", "sang");
    assert_eq!(env.push(&a, &[da.clone(), med("MA", 10), snooze("S", "2026-11-18", "toi")]).await.0, 200);

    // AC-8: B không thấy gì; id của A và id không tồn tại cho cùng một 404.
    assert!(env.pull(&b, None).await.0.is_empty());
    let r1 = env.get_rec(&b, "intake_record", "X").await;
    let r2 = env.get_rec(&b, "intake_record", "khong-co").await;
    assert_err(&r1, 404, "not_found");
    assert_eq!(r1, r2);
    assert_eq!(env.get_rec(&a, "intake_record", "X").await.0, 200);

    // AC-9: B đẩy cùng id (và bia mộ cùng id của A): 200, bản của A nguyên vẹn.
    let mut db = intake("X", "M2", "2026-11-19", "toi");
    db["data"]["pills"] = json!(5);
    assert_eq!(env.push(&b, &[db.clone(), tomb("medication", "MA"), tomb("dose_snooze", "S")]).await.0, 200);
    let (pa, _) = env.pull(&a, None).await;
    assert_eq!(pa.len(), 3);
    assert_eq!(find(&pa, "intake_record", "X").unwrap(), &json!({"kind":"intake_record","id":"X","deleted":false,"data":da["data"]}));
    assert!(pa.iter().all(|c| c["deleted"] == false));
    let (pb, _) = env.pull(&b, None).await;
    assert_eq!(pb.len(), 3);
    assert_eq!(find(&pb, "intake_record", "X").unwrap()["data"], db["data"]);
    env.cleanup().await;
}

// AC-11
#[tokio::test]
async fn push_is_idempotent() {
    let env = Env::start().await;
    let (t, _) = env.login_sub("idem").await;
    let batch = [med("m1", 5), intake("i1", "m1", "2026-11-18", "sang"), snooze("s1", "2026-11-18", "trua"), tomb("skip_record", "k1")];
    assert_eq!(env.push(&t, &batch).await.0, 200);
    let (first, cur) = env.pull(&t, None).await;
    assert_eq!(first.len(), 4);
    let rs = tokio::join!(env.push(&t, &batch), env.push(&t, &batch), env.push(&t, &batch), env.push(&t, &batch), env.push(&t, &batch));
    for r in [&rs.0, &rs.1, &rs.2, &rs.3, &rs.4] {
        assert_eq!(r.0, 200, "{}", r.1);
    }
    let (again, _) = env.pull(&t, None).await;
    assert_eq!(again.len(), 4);
    // Đẩy lại y nguyên không đổi con trỏ: máy khác không phải tải lại.
    assert!(env.pull(&t, Some(&cur)).await.0.is_empty());
    env.cleanup().await;
}

// AC-12
#[tokio::test]
async fn bulk_sync_roundtrip_with_photos_and_cursor() {
    let env = Env::start().await;
    let (d1, _) = env.login_sub("bulk").await;
    let (d2, _) = env.login_sub("bulk").await;
    let photo = |n: usize| -> String { (0..n * 4 / 3).map(|i| b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"[(i * 7 + i / 64) % 64] as char).collect() };
    let mut batch = vec![];
    for i in 0..10 {
        batch.push(rec("prescription", &format!("p{i}"), json!({"name": format!("Nhóm {i}"), "startDate": "2026-11-01T00:00:00Z"})));
        batch.push(rec("course", &format!("c{i}"), json!({"prescriptionID": format!("p{i}"), "startDate": "2026-11-01T00:00:00Z", "endDate": null, "rating": 4})));
    }
    for i in 0..12 {
        let mut m = med(&format!("m{i}"), 30 + i);
        m["data"]["spacingMinHours"] = json!(4.5);
        m["data"]["name"] = json!(format!("Thuốc số {i} có dấu: ă â ê ô ơ ư"));
        match i {
            0 => m["data"]["photo"] = json!(photo(MB)),
            1 => m["data"]["photo"] = json!(photo(3 * MB)),
            _ => {}
        }
        batch.push(m);
    }
    for i in 0..30 {
        batch.push(intake(&format!("i{i}"), "m0", "2026-11-18", ["sang", "trua", "toi"][i % 3]));
    }
    for i in 0..25 {
        batch.push(snooze(&format!("s{i}"), "2026-11-17", "sang"));
    }
    for i in 0..32 {
        batch.push(rec("skip_record", &format!("k{i}"), json!({"dayID": "2026-11-16", "slotRaw": "toi", "at": "2026-11-16T14:00:00Z"})));
    }
    batch.push(rec("slot_times", "slot_times", json!({"sang": 450, "trua": 750, "toi": 1140})));
    assert_eq!(batch.len(), 120);
    assert_eq!(env.push(&d1, &batch).await.0, 200);

    let (got, cur) = env.pull(&d2, None).await;
    assert_eq!(got.len(), 120);
    for b in &batch {
        let g = find(&got, b["kind"].as_str().unwrap(), b["id"].as_str().unwrap()).expect("thiếu bản ghi");
        assert_eq!(g["data"], b["data"], "lệch {}", b["id"]);
        assert_eq!(g["deleted"], false);
    }
    assert_eq!(find(&got, "medication", "m1").unwrap()["data"]["photo"].as_str().unwrap().len(), photo(3 * MB).len());
    assert!(env.pull(&d2, Some(&cur)).await.0.is_empty());
    assert_eq!(env.pull(&d2, Some(&cur)).await.1, cur); // không có gì mới thì con trỏ giữ nguyên

    let mut edit = med("m5", 99);
    edit["data"]["name"] = json!("đã sửa");
    assert_eq!(env.push(&d1, &[intake("i-new", "m0", "2026-11-19", "sang"), edit]).await.0, 200);
    let (delta, _) = env.pull(&d2, Some(&cur)).await;
    assert_eq!(delta.len(), 2);
    assert!(find(&delta, "intake_record", "i-new").is_some() && find(&delta, "medication", "m5").is_some());
    env.cleanup().await;
}

// AC-13, AC-14
#[tokio::test]
async fn intake_records_are_append_only_and_tombstones_stick() {
    let env = Env::start().await;
    let (d1, _) = env.login_sub("intake").await;
    let (d2, _) = env.login_sub("intake").await;
    let (i1, i2) = (intake("I1", "M", "2026-11-18", "sang"), intake("I2", "M", "2026-11-18", "sang"));
    assert_eq!(env.push(&d1, &[i1.clone()]).await.0, 200);
    assert_eq!(env.push(&d2, &[i2.clone(), intake("I3", "M", "2026-11-18", "trua")]).await.0, 200);
    assert_eq!(env.push(&d1, &[i1.clone(), i2.clone()]).await.0, 200);
    for t in [&d1, &d2] {
        assert_eq!(live_ids(&env.pull(t, None).await.0, "intake_record"), ["I1", "I2", "I3"]);
    }
    // IntakeRecord không sửa được: đẩy lại cùng id với nội dung khác thì giữ bản đầu.
    let mut changed = i1.clone();
    changed["data"]["pills"] = json!(9);
    assert_eq!(env.push(&d2, &[changed]).await.0, 200);
    assert_eq!(find(&env.pull(&d1, None).await.0, "intake_record", "I1").unwrap()["data"]["pills"], 1);

    let (_, cur) = env.pull(&d2, None).await;
    assert_eq!(env.push(&d1, &[tomb("intake_record", "I1")]).await.0, 200);
    let (delta, _) = env.pull(&d2, Some(&cur)).await;
    assert_eq!(delta, [json!({"kind":"intake_record","id":"I1","deleted":true})]);
    assert_eq!(env.push(&d1, &[tomb("intake_record", "I1")]).await.0, 200); // lặp lại: không đổi
    assert_eq!(env.push(&d2, &[i1.clone()]).await.0, 200); // lô cũ chưa biết đã xoá
    for t in [&d1, &d2] {
        let (all, _) = env.pull(t, None).await;
        assert_eq!(live_ids(&all, "intake_record"), ["I2", "I3"]);
        assert_eq!(find(&all, "intake_record", "I1").unwrap()["deleted"], true);
    }
    assert!(env.pull(&d2, Some(&env.pull(&d2, None).await.1)).await.0.is_empty());

    // Bia mộ đến trước bản ghi.
    assert_eq!(env.push(&d1, &[tomb("intake_record", "I9")]).await.0, 200);
    assert_eq!(env.push(&d2, &[intake("I9", "M", "2026-11-18", "toi")]).await.0, 200);
    assert_eq!(live_ids(&env.pull(&d1, None).await.0, "intake_record"), ["I2", "I3"]);
    env.cleanup().await;
}

// AC-15
#[tokio::test]
async fn last_push_wins_for_editable_kinds() {
    let env = Env::start().await;
    let (d1, _) = env.login_sub("lww").await;
    let (d2, _) = env.login_sub("lww").await;
    let v = |kind: &str, n: i64, clock: &str| -> Value {
        match kind {
            "medication" => rec(kind, "id1", json!({"totalPills": n, "editedAt": clock})),
            "dose_snooze" => rec(kind, "id1", json!({"dayID": "2026-11-18", "slotRaw": "sang", "until": clock, "n": n})),
            "skip_record" => rec(kind, "id1", json!({"dayID": "2026-11-18", "slotRaw": "sang", "at": clock, "n": n})),
            "slot_times" => rec(kind, "slot_times", json!({"sang": n, "editedAt": clock})),
            "care_record" => rec(kind, "id1", json!({"typeRaw": "reading", "at": n, "payload": "e30="})),
            _ => rec(kind, "id1", json!({"n": n, "editedAt": clock})),
        }
    };
    for kind in ["medication", "prescription", "course", "dose_snooze", "skip_record", "slot_times", "care_record"] {
        // Bản 2 có đồng hồ muộn hơn nhưng đẩy trước; bản 1 (đồng hồ sớm hơn) đẩy sau cùng thì thắng (theo thứ tự server nhận).
        assert_eq!(env.push(&d1, &[v(kind, 10, "2026-11-18T01:00:00Z")]).await.0, 200);
        assert_eq!(env.push(&d2, &[v(kind, 20, "2026-11-18T09:00:00Z")]).await.0, 200);
        assert_eq!(env.push(&d1, &[v(kind, 30, "2026-11-18T00:00:00Z")]).await.0, 200);
        let id = if kind == "slot_times" { "slot_times" } else { "id1" };
        for t in [&d1, &d2] {
            let (all, _) = env.pull(t, None).await;
            assert_eq!(all.iter().filter(|c| c["kind"] == kind).count(), 1, "{kind}");
            assert_eq!(find(&all, kind, id).unwrap()["data"], v(kind, 30, "2026-11-18T00:00:00Z")["data"], "{kind}");
        }
    }
    env.cleanup().await;
}

// AC-16
#[tokio::test]
async fn invalid_batches_are_rejected_whole_and_size_limit() {
    let env = Env::start().await;
    let (t, _) = env.login_sub("valid").await;
    let good = [med("g1", 1), intake("g2", "m", "2026-11-18", "sang"), snooze("g3", "2026-11-18", "toi"), med("g4", 2), intake("g5", "m", "2026-11-18", "trua")];
    let mut no_id = med("x", 1);
    no_id.as_object_mut().unwrap().remove("id");
    let mut bad_day = intake("x", "m", "2026-11-18", "sang");
    bad_day["data"]["dayID"] = json!("18/11/2026");
    let mut bad_day2 = intake("x", "m", "2026-13-40", "sang");
    bad_day2["data"]["dayID"] = json!("2026-13-40");
    let bad_slot = intake("x", "m", "2026-11-18", "chieu");
    let mut neg = intake("x", "m", "2026-11-18", "sang");
    neg["data"]["pills"] = json!(-1);
    let neg_med = med("x", -3);
    let no_data = json!({"kind": "medication", "id": "x"});
    let bad_kind = rec("thuoc", "x", json!({}));
    let bad_single = rec("slot_times", "khac", json!({}));
    let bad_care = rec("care_record", "x", json!({"typeRaw": "reading", "payload": 5}));
    for bad in [bad_care, no_id, bad_day, bad_day2, bad_slot, neg, neg_med, no_data, bad_kind, bad_single] {
        let mut batch = good.to_vec();
        batch.push(bad.clone());
        assert_err(&env.push(&t, &batch).await, 400, "validation_failed");
        assert!(env.pull(&t, None).await.0.is_empty(), "lô sai {bad} vẫn bị lưu một phần");
    }
    assert_err(&env.push_raw(&t, "{hỏng".into()).await, 400, "invalid_request");
    assert_err(&env.push_raw(&t, json!({"changes": "x"}).to_string()).await, 400, "invalid_request");
    assert_err(&env.pull_page(&t, Some("abc"), 10).await, 400, "invalid_request");

    // 10 MB + 1 KB: 413, không lưu gì. 10 MB - 1 KB hợp lệ: 200, lưu đủ.
    let pad = |total: usize| -> String {
        let head = r#"{"changes":[{"kind":"medication","id":"big","data":{"photo":""#;
        let tail = r#""}}]}"#;
        format!("{head}{}{tail}", "A".repeat(total - head.len() - tail.len()))
    };
    let r = env.push_raw(&t, pad(10 * MB + 1024)).await;
    assert_err(&r, 413, "payload_too_large");
    assert!(env.pull(&t, None).await.0.is_empty());
    assert_eq!(env.push_raw(&t, pad(10 * MB - 1024)).await.0, 200);
    let (all, _) = env.pull(&t, None).await;
    assert_eq!(all.len(), 1);
    assert!(all[0]["data"]["photo"].as_str().unwrap().len() > 10 * MB - 2048);
    assert_eq!(env.get_rec(&t, "medication", "big").await.0, 200); // backend không văng
    env.cleanup().await;
}

// AC-48, AC-49, AC-51
#[tokio::test]
async fn tombstones_do_not_cascade_and_nothing_is_dropped_on_conflicts() {
    let env = Env::start().await;
    let (d1, _) = env.login_sub("rules").await;
    let (d2, _) = env.login_sub("rules").await;
    let day = "2026-11-18";
    let k1 = rec("skip_record", "K1", json!({"dayID": day, "slotRaw": "sang", "at": "2026-11-18T01:00:00Z"}));
    assert_eq!(env.push(&d1, &[med("M1", 1), intake("I1", "M1", day, "sang"), snooze("S1", day, "trua"), k1.clone(), med("M2", 1), intake("I2", "M2", day, "sang")]).await.0, 200);
    let (_, cur) = env.pull(&d2, None).await;

    // (b) chỉ bia mộ của cha: con vẫn còn.
    assert_eq!(env.push(&d1, &[tomb("medication", "M1")]).await.0, 200);
    let (all, _) = env.pull(&d2, None).await;
    assert_eq!(live_ids(&all, "medication"), ["M2"]);
    assert_eq!(live_ids(&all, "intake_record"), ["I1", "I2"]);
    assert_eq!(live_ids(&all, "dose_snooze"), ["S1"]);
    assert_eq!(live_ids(&all, "skip_record"), ["K1"]);
    // (a) bia mộ cha + con trong một lô: chỉ M2 và con còn.
    assert_eq!(env.push(&d1, &[tomb("intake_record", "I1"), tomb("dose_snooze", "S1"), tomb("skip_record", "K1")]).await.0, 200);
    let (all, _) = env.pull(&d2, None).await;
    assert_eq!(live_ids(&all, "medication"), ["M2"]);
    assert_eq!(live_ids(&all, "intake_record"), ["I2"]);
    assert!(live_ids(&all, "dose_snooze").is_empty() && live_ids(&all, "skip_record").is_empty());
    assert_eq!(env.pull(&d2, Some(&cur)).await.0.len(), 4); // 4 bia mộ mới cho máy đã kéo trước đó
    // (d) máy khác đẩy bản sửa của Medication đã có bia mộ: không hiện lại.
    assert_eq!(env.push(&d2, &[med("M1", 77)]).await.0, 200);
    let (all, _) = env.pull(&d1, None).await;
    assert_eq!(live_ids(&all, "medication"), ["M2"]);
    assert_eq!(find(&all, "medication", "M1").unwrap()["deleted"], true);
    // (c) bia mộ đến trước bản ghi.
    assert_eq!(env.push(&d1, &[tomb("medication", "M3")]).await.0, 200);
    assert_eq!(env.push(&d2, &[med("M3", 1)]).await.0, 200);
    assert_eq!(live_ids(&env.pull(&d1, None).await.0, "medication"), ["M2"]);

    // AC-49: Intake + Snooze/Skip cùng cữ, cả hai thứ tự: giữ cả hai.
    for (order, other) in [(0, snooze("S9", day, "toi")), (1, rec("skip_record", "K9", json!({"dayID": day, "slotRaw": "toi", "at": "x"})))] {
        let i = intake(&format!("I9-{order}"), "M2", day, "toi");
        let (first, second) = if order == 0 { (i.clone(), other.clone()) } else { (other.clone(), i.clone()) };
        assert_eq!(env.push(&d1, &[first]).await.0, 200);
        assert_eq!(env.push(&d2, &[second]).await.0, 200);
        for t in [&d1, &d2] {
            let (all, _) = env.pull(t, None).await;
            assert!(find(&all, "intake_record", i["id"].as_str().unwrap()).is_some());
            assert!(find(&all, other["kind"].as_str().unwrap(), other["id"].as_str().unwrap()).is_some());
        }
    }

    // AC-51: hai Course đang mở của cùng một Prescription.
    let course = |id: &str| rec("course", id, json!({"prescriptionID": "P", "startDate": "2026-11-18T00:00:00Z", "endDate": null}));
    assert_eq!(env.push(&d1, &[rec("prescription", "P", json!({"name": "N"})), course("C1")]).await.0, 200);
    assert_eq!(env.push(&d2, &[course("C2")]).await.0, 200);
    assert_eq!(env.push(&d1, &[course("C1"), course("C2")]).await.0, 200);
    assert_eq!(env.push(&d2, &[course("C2"), course("C1")]).await.0, 200);
    for t in [&d1, &d2] {
        let (all, _) = env.pull(t, None).await;
        assert_eq!(live_ids(&all, "course"), ["C1", "C2"]);
        assert!(["C1", "C2"].iter().all(|c| find(&all, "course", c).unwrap()["data"]["endDate"].is_null()));
    }
    env.cleanup().await;
}

// AC-2 (GĐ2), AC-10 (GĐ2)
#[tokio::test]
async fn sync_returns_503_when_mongo_down_and_logs_stay_clean() {
    require_mongo().await;
    let target = mongo_uri().trim_start_matches("mongodb://").to_string();
    let mut proxy = Proxy::start(target).await;
    let uri = format!("mongodb://127.0.0.1:{}/?directConnection=true", proxy.port);
    let env = Env::start_with(&uri, Duration::from_secs(3600)).await;
    let (t, _) = env.login_sub("down-user").await;
    let mut m = med("down-m", 1);
    m["data"]["name"] = json!("Thuoc-bi-mat-xyz");
    m["data"]["photo"] = json!("QU5ILUJJLU1BVA==");
    assert_eq!(env.push(&t, &[intake("seed", "down-m", "2026-11-18", "sang")]).await.0, 200);
    proxy.stop().await;
    assert_err(&env.push(&t, &[m.clone()]).await, 503, "db_unavailable");
    assert_err(&env.pull_page(&t, None, 10).await, 503, "db_unavailable");
    assert_err(&env.get_rec(&t, "intake_record", "seed").await, 503, "db_unavailable");
    proxy.resume().await;
    let mut ok = false;
    for _ in 0..30 {
        if env.pull_page(&t, None, 10).await.0 == 200 {
            ok = true;
            break;
        }
        tokio::time::sleep(Duration::from_millis(500)).await;
    }
    assert!(ok, "không tự phục hồi");
    assert_eq!(env.pull(&t, None).await.0.len(), 1); // lô đẩy lúc Mongo dừng không được lưu
    assert_eq!(env.push(&t, &[m]).await.0, 200);
    let log = logs();
    assert!(log.contains("/v1/sync/push"));
    for secret in [t.as_str(), "Thuoc-bi-mat-xyz", "QU5ILUJJLU1BVA=="] {
        assert!(!log.contains(secret), "log lộ: {secret}");
    }
    env.cleanup().await;
}

// ===== GĐ3: Email OTP + nhiều nhà cung cấp (AC-56..65, 69, 70) =====
const REQ: &str = "/v1/auth/email/request";
const VER: &str = "/v1/auth/email/verify";

impl Env {
    /// Trả (mã trạng thái, thân, Retry-After).
    async fn post_h(&self, path: &str, body: &str) -> (u16, Value, Option<String>) {
        let r = self.http.post(format!("{}{path}", self.base)).body(body.to_string()).send().await.unwrap();
        let (status, retry) = (r.status().as_u16(), r.headers().get("retry-after").map(|h| h.to_str().unwrap().to_string()));
        let text = r.text().await.unwrap();
        (status, serde_json::from_str(&text).unwrap_or_else(|_| panic!("thân không phải JSON: {text}")), retry)
    }
    async fn send_code(&self, email: &str) -> (u16, Value, Option<String>) {
        self.post_h(REQ, &json!({"email": email}).to_string()).await
    }
    async fn verify_raw(&self, body: &str) -> (u16, Value) {
        let (s, v, _) = self.post_h(VER, body).await;
        (s, v)
    }
    async fn verify(&self, email: &str, code: &str) -> (u16, Value) {
        self.verify_raw(&json!({"email": email, "code": code}).to_string()).await
    }
    fn mails(&self) -> usize {
        self.mailer.sent.lock().unwrap().len()
    }
    /// Mã trong thư mới nhất.
    fn last_code(&self) -> String {
        let body = self.mailer.sent.lock().unwrap().last().unwrap().2.clone();
        digit_runs(&body).into_iter().find(|r| r.len() == 6).unwrap()
    }
    /// Gửi mã rồi lấy mã từ thư.
    async fn code_for(&self, email: &str) -> String {
        assert_eq!(self.send_code(email).await.0, 200);
        self.last_code()
    }
    async fn email_login(&self, email: &str) -> (String, String) {
        let code = self.code_for(email).await;
        let (s, v) = self.verify(email, &code).await;
        assert_eq!(s, 200, "{v}");
        (v["session_token"].as_str().unwrap().into(), v["account_id"].as_str().unwrap().into())
    }
}

fn digit_runs(s: &str) -> Vec<String> {
    s.split(|c: char| !c.is_ascii_digit()).filter(|r| !r.is_empty()).map(String::from).collect()
}
fn wrong_code(code: &str) -> String {
    if code == "000000" { "000001".into() } else { "000000".into() }
}
fn no_limits(c: &mut Config) {
    c.otp_resend = Duration::ZERO;
    c.otp_max_per_hour = 1000;
}

// AC-56, 58
#[tokio::test]
async fn otp_happy_path_and_same_response_for_known_and_unknown_email() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let r = env.send_code("  Nguoi.Dung@Example.COM ").await;
    assert_eq!((r.0, r.1.to_string()), (200, r#"{"status":"ok"}"#.to_string()));
    assert_eq!(env.mails(), 1);
    let (to, _, body) = env.mailer.sent.lock().unwrap()[0].clone();
    assert_eq!(to, "nguoi.dung@example.com");
    assert_eq!(digit_runs(&body).iter().filter(|r| r.len() == 6).count(), 1, "{body}");
    assert!(body.contains("10 phút"), "{body}");
    let code = env.last_code();
    assert_eq!(code.len(), 6);
    assert!(!r.1.to_string().contains(&code));

    let (s, v) = env.verify("nguoi.dung@example.com", &code).await;
    assert_eq!(s, 200, "{v}");
    assert!(v["session_token"].as_str().unwrap().len() >= 32 && v["expires_at"].as_str().unwrap().ends_with('Z'));
    let (tok, acc) = (v["session_token"].as_str().unwrap().to_string(), v["account_id"].as_str().unwrap().to_string());
    assert_eq!(env.me(&tok).await.1["account_id"], acc.as_str());

    // Email đã có tài khoản: phản hồi y hệt; đăng nhập lại (gõ khác hoa/thường, khoảng trắng) ra cùng account id.
    let again = env.send_code("NGUOI.DUNG@example.com").await;
    assert_eq!((again.0, again.1.to_string()), (200, r#"{"status":"ok"}"#.to_string()));
    let (_, acc2) = env.email_login("  nguoi.dung@EXAMPLE.com").await;
    assert_eq!(acc, acc2);
    let (_, other) = env.email_login("khac@example.com").await;
    assert_ne!(acc, other);
    // Phiên dùng cơ chế chung: đăng xuất thu hồi.
    assert_eq!(env.logout(&tok).await.0, 200);
    assert_err(&env.me(&tok).await, 401, "unauthorized");
    env.cleanup().await;
}

// AC-56 (N phút)
#[tokio::test]
async fn otp_mail_states_minutes_rounded_up() {
    for (ttl, text) in [(3, "1 phút"), (60, "1 phút"), (61, "2 phút"), (600, "10 phút")] {
        let env = Env::start_cfg(&mongo_uri(), |c| c.otp_ttl = Duration::from_secs(ttl)).await;
        assert_eq!(env.send_code("a@b.co").await.0, 200);
        let body = env.mailer.sent.lock().unwrap()[0].2.clone();
        assert!(body.contains(text), "ttl {ttl}: {body}");
        assert_eq!(digit_runs(&body).iter().filter(|r| r.len() == 6).count(), 1);
        env.cleanup().await;
    }
}

// AC-57, 59 (400)
#[tokio::test]
async fn otp_bad_requests_are_400_and_send_nothing() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let long_local = format!("{}@b.c", "a".repeat(65));
    let long_all = format!("a@{}.com", "b".repeat(250));
    let bad_emails = ["", "   ", "a", "a@", "@b.c", "a@b", "a@@b.c", "a@b@c.d", "a@.com", "a@b.", "a@b..c", "a b@c.d", "a@b .c", "a\u{0}b@c.d", "x1<nannhan@c.d>", "\"x\"@c.d", "a,b@c.d", "a@c.d>", long_local.as_str(), long_all.as_str()];
    for e in bad_emails {
        assert_err(&env.call(env.http.post(format!("{}{REQ}", env.base)).body(json!({"email": e}).to_string())).await, 400, "invalid_request");
        assert_err(&env.verify(e, "123456").await, 400, "invalid_request");
    }
    for body in ["", "{hỏng", "{}", r#"{"email":null}"#, r#"{"email":5}"#, "[]"] {
        assert_err(&env.call(env.http.post(format!("{}{REQ}", env.base)).body(body.to_string())).await, 400, "invalid_request");
    }
    assert_eq!(env.mails(), 0);
    for body in ["", "{hỏng", r#"{"email":"a@b.co"}"#, r#"{"code":"123456"}"#, r#"{"email":"a@b.co","code":123456}"#, r#"{"email":"a@b.co","code":null}"#] {
        assert_err(&env.verify_raw(body).await, 400, "invalid_request");
    }
    for code in ["12345", "1234567", "12a456", " 123456 ", "１２３４５６", ""] {
        assert_err(&env.verify("a@b.co", code).await, 400, "invalid_request");
    }
    // 400 không tính vào số lần thử và không tạo tài khoản/mã.
    let code = env.code_for("a@b.co").await;
    for _ in 0..8 {
        assert_err(&env.verify("a@b.co", "12345").await, 400, "invalid_request");
    }
    assert_eq!(env.verify("a@b.co", &code).await.0, 200);
    env.cleanup().await;
}

// AC-59 (thứ tự), 60, 61
#[tokio::test]
async fn otp_error_order_expiry_single_use_and_replacement() {
    let env = Env::start_cfg(&mongo_uri(), |c| {
        no_limits(c);
        c.otp_ttl = Duration::from_secs(2);
    })
    .await;
    // chưa từng yêu cầu: otp_expired (cùng thân với hết hạn)
    let never = env.verify("chua@b.co", "123456").await;
    assert_err(&never, 401, "otp_expired");
    let c1 = env.code_for("a@b.co").await;
    assert_err(&env.verify("a@b.co", &wrong_code(&c1)).await, 401, "otp_invalid");
    assert_eq!(env.verify("a@b.co", &c1).await.0, 200);
    let again = env.verify("a@b.co", &c1).await;
    assert_err(&again, 401, "otp_expired");
    assert_eq!(again.1, never.1);
    // mã mới thay mã cũ
    let c2 = env.code_for("a@b.co").await;
    let c3 = env.code_for("a@b.co").await;
    if c2 != c3 {
        assert_err(&env.verify("a@b.co", &c2).await, 401, "otp_expired");
    }
    assert_eq!(env.verify("a@b.co", &c3).await.0, 200);
    // hết hạn: dù đúng hay sai đều otp_expired
    let c4 = env.code_for("a@b.co").await;
    tokio::time::sleep(Duration::from_millis(2300)).await;
    assert_err(&env.verify("a@b.co", &wrong_code(&c4)).await, 401, "otp_expired");
    assert_err(&env.verify("a@b.co", &c4).await, 401, "otp_expired");
    env.cleanup().await;
}

// AC-62
#[tokio::test]
async fn otp_attempt_limit() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let c = env.code_for("a@b.co").await;
    for _ in 0..5 {
        assert_err(&env.verify("a@b.co", &wrong_code(&c)).await, 401, "otp_invalid");
    }
    assert_err(&env.verify("a@b.co", &c).await, 401, "otp_expired"); // lần 6, kể cả đúng
    assert_err(&env.verify("a@b.co", &wrong_code(&c)).await, 401, "otp_expired");
    // mã mới: đếm lại từ 0, nhập đúng ở lần thứ 5 vẫn vào được
    let c = env.code_for("a@b.co").await;
    for _ in 0..4 {
        assert_err(&env.verify("a@b.co", &wrong_code(&c)).await, 401, "otp_invalid");
    }
    assert_eq!(env.verify("a@b.co", &c).await.0, 200);
    // khoá theo mã, không khoá email; email khác không bị ảnh hưởng
    let c = env.code_for("a@b.co").await;
    assert_eq!(env.verify("a@b.co", &c).await.0, 200);
    env.cleanup().await;
}

// AC-63
#[tokio::test]
async fn otp_rate_limits_with_retry_after() {
    let env = Env::start_cfg(&mongo_uri(), |c| c.otp_resend = Duration::from_secs(60)).await;
    let c1 = env.code_for("a@b.co").await;
    let r = env.send_code(" A@B.co").await;
    assert_err(&(r.0, r.1.clone()), 429, "rate_limited");
    let ra: u64 = r.2.unwrap().parse().unwrap();
    assert!((59..=60).contains(&ra), "{ra}");
    assert_eq!(env.mails(), 1);
    assert_eq!(env.verify("a@b.co", &c1).await.0, 200); // mã trước vẫn dùng được
    assert_eq!(env.send_code("khac@b.co").await.0, 200); // email khác không bị ảnh hưởng
    env.cleanup().await;

    // giãn cách ngắn: hết giãn cách thì gửi được; Retry-After làm tròn lên, luôn >= 1
    let env = Env::start_cfg(&mongo_uri(), |c| c.otp_resend = Duration::from_secs(2)).await;
    assert_eq!(env.send_code("a@b.co").await.0, 200);
    tokio::time::sleep(Duration::from_millis(1700)).await;
    let r = env.send_code("a@b.co").await;
    assert_eq!((r.0, r.2.as_deref()), (429, Some("1")));
    tokio::time::sleep(Duration::from_millis(500)).await;
    assert_eq!(env.send_code("a@b.co").await.0, 200);
    env.cleanup().await;

    // giới hạn mỗi giờ (cửa sổ trượt 3600 giây); vi phạm cả hai thì lấy giá trị lớn hơn
    let env = Env::start_cfg(&mongo_uri(), |c| {
        c.otp_resend = Duration::ZERO;
        c.otp_max_per_hour = 3;
    })
    .await;
    for _ in 0..3 {
        assert_eq!(env.send_code("a@b.co").await.0, 200);
    }
    let r = env.send_code("a@b.co").await;
    let ra: u64 = r.2.clone().unwrap().parse().unwrap();
    assert_eq!(r.0, 429);
    assert!((3598..=3600).contains(&ra), "{ra}");
    assert_eq!(env.mails(), 3);
    assert_eq!(env.send_code("khac@b.co").await.0, 200);
    env.cleanup().await;
    let env = Env::start_cfg(&mongo_uri(), |c| {
        c.otp_resend = Duration::from_secs(60);
        c.otp_max_per_hour = 1;
    })
    .await;
    assert_eq!(env.send_code("a@b.co").await.0, 200);
    let ra: u64 = env.send_code("a@b.co").await.2.unwrap().parse().unwrap();
    assert!(ra > 3500, "{ra}");
    env.cleanup().await;
}

// Giới hạn theo IP: nhiều email khác nhau từ cùng một nơi
#[tokio::test]
async fn otp_rate_limit_per_ip() {
    let from = async |env: &Env, ip: &str, email: &str| {
        let r = env.http.post(format!("{}{REQ}", env.base)).header("X-Forwarded-For", ip).body(json!({"email": email}).to_string()).send().await.unwrap();
        (r.status().as_u16(), r.headers().get("retry-after").map(|h| h.to_str().unwrap().parse::<u64>().unwrap()))
    };
    let env = Env::start_cfg(&mongo_uri(), |c| {
        c.client_ip_header = Some("X-Forwarded-For".into());
        c.otp_max_per_ip_hour = 2;
    })
    .await;
    assert_eq!(from(&env, "203.0.113.7", "a@b.co").await.0, 200);
    assert_eq!(from(&env, "203.0.113.7", "a@b.co").await.0, 429); // bị chặn theo email: không tốn lượt của IP
    assert_eq!(from(&env, "9.9.9.9, 203.0.113.7", "b@b.co").await.0, 200);
    let (status, retry) = from(&env, "8.8.8.8, 203.0.113.7", "c@b.co").await; // khai IP giả phía trước không thoát
    assert_eq!(status, 429);
    assert!((3590..=3600).contains(&retry.unwrap()), "{retry:?}");
    assert_eq!(env.mails(), 2);
    assert_eq!(from(&env, "203.0.113.8", "c@b.co").await.0, 200); // nơi khác không bị ảnh hưởng
    // gửi thư hỏng vẫn tính lượt của IP
    env.mailer.fail.store(true, Ordering::SeqCst);
    assert_eq!(from(&env, "203.0.113.8", "d@b.co").await.0, 503);
    assert_eq!(from(&env, "203.0.113.8", "e@b.co").await.0, 429);
    env.cleanup().await;

    // không khai header tin cậy thì bỏ qua header, không giới hạn theo IP
    let env = Env::start_cfg(&mongo_uri(), |c| c.otp_max_per_ip_hour = 1).await;
    assert_eq!(from(&env, "203.0.113.7", "a@b.co").await.0, 200);
    assert_eq!(from(&env, "203.0.113.7", "b@b.co").await.0, 200);
    env.cleanup().await;
}

// AC-65
#[tokio::test]
async fn otp_mailer_failure_is_503_and_does_not_count_or_replace_code() {
    let env = Env::start_cfg(&mongo_uri(), |c| {
        c.otp_resend = Duration::from_secs(60);
        c.otp_max_per_hour = 2;
    })
    .await;
    env.mailer.fail.store(true, Ordering::SeqCst);
    for _ in 0..3 {
        assert_err(&env.send_code("a@b.co").await.into_pair(), 503, "email_unavailable");
    }
    env.mailer.fail.store(false, Ordering::SeqCst);
    let c1 = env.code_for("a@b.co").await; // không bị 429 vì các lần thất bại
    env.mailer.fail.store(true, Ordering::SeqCst);
    env.mailer.sent.lock().unwrap().clear();
    // thất bại khi đã có mã: mã cũ vẫn dùng được (và lỗi 503 được ưu tiên hơn 429 chỉ khi không bị giới hạn)
    assert_err(&env.send_code("khac@b.co").await.into_pair(), 503, "email_unavailable");
    env.mailer.fail.store(false, Ordering::SeqCst);
    assert_eq!(env.verify("a@b.co", &c1).await.0, 200);
    assert_eq!(env.mails(), 0);
    env.cleanup().await;

    // thất bại không thay mã cũ
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let c1 = env.code_for("a@b.co").await;
    env.mailer.fail.store(true, Ordering::SeqCst);
    assert_err(&env.send_code("a@b.co").await.into_pair(), 503, "email_unavailable");
    assert_eq!(env.verify("a@b.co", &c1).await.0, 200);
    env.cleanup().await;
}

trait IntoPair {
    fn into_pair(self) -> (u16, Value);
}
impl IntoPair for (u16, Value, Option<String>) {
    fn into_pair(self) -> (u16, Value) {
        (self.0, self.1)
    }
}

// AC-65 (chưa cấu hình gửi thư): backend dùng cấu hình thật không có SMTP_HOST
#[tokio::test]
async fn otp_without_smtp_config_is_email_unavailable() {
    require_mongo().await;
    let cfg = Config { mongo_db: format!("test_{}", uniq()), listen: "127.0.0.1:0".parse().unwrap(), ..Config::from_lookup(|_| None).unwrap() };
    assert!(cfg.smtp.is_none());
    let db = cfg.mongo_db.clone();
    let state = medicine_backend::build_state(cfg).await.unwrap();
    let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", l.local_addr().unwrap());
    tokio::spawn(axum::serve(l, router(state)).into_future());
    let r = reqwest::Client::new().post(format!("{base}{REQ}")).body(r#"{"email":"a@b.co"}"#).send().await.unwrap();
    assert_eq!(r.status().as_u16(), 503);
    assert_eq!(r.json::<Value>().await.unwrap()["error"]["code"], "email_unavailable");
    let _ = mongodb::Client::with_uri_str(mongo_uri()).await.unwrap().database(&db).drop().await;
}

// AC-65 (Mongo dừng)
#[tokio::test]
async fn otp_mongo_down_is_503_db_unavailable_before_mailer() {
    require_mongo().await;
    let target = mongo_uri().trim_start_matches("mongodb://").to_string();
    let mut proxy = Proxy::start(target).await;
    let uri = format!("mongodb://127.0.0.1:{}/?directConnection=true", proxy.port);
    let env = Env::start_cfg(&uri, no_limits).await;
    let code = env.code_for("a@b.co").await;
    proxy.stop().await;
    env.mailer.fail.store(true, Ordering::SeqCst); // cả bộ gửi thư cũng hỏng: db_unavailable vẫn thắng
    assert_err(&env.send_code("a@b.co").await.into_pair(), 503, "db_unavailable");
    assert_err(&env.verify("a@b.co", &code).await, 503, "db_unavailable");
    assert_err(&env.verify_raw("{hỏng").await, 400, "invalid_request");
    assert_err(&env.verify("a@b.co", "123").await, 400, "invalid_request");
    proxy.resume().await;
    env.mailer.fail.store(false, Ordering::SeqCst);
    let mut ok = false;
    for _ in 0..30 {
        if env.verify("a@b.co", &code).await.0 == 200 {
            ok = true;
            break;
        }
        tokio::time::sleep(Duration::from_millis(500)).await;
    }
    assert!(ok, "không phục hồi sau khi bật lại Mongo (mã không bị tiêu khi DB dừng)");
    env.cleanup().await;
}

// AC-64
#[tokio::test]
async fn otp_logs_and_database_contain_no_plain_email_or_code() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let email = "bi.mat.xyz@example.com";
    let code = env.code_for(email).await;
    let wrong = wrong_code(&code);
    let _ = env.verify(email, &wrong).await;
    let dump = || async {
        let c = mongodb::Client::with_uri_str(mongo_uri()).await.unwrap().database(&env.db);
        let mut dump = String::new();
        for name in c.list_collection_names().await.unwrap() {
            let mut cur = c.collection::<mongodb::bson::Document>(&name).find(doc! {}).await.unwrap();
            while cur.advance().await.unwrap() {
                dump += &cur.deserialize_current().unwrap().to_string();
            }
        }
        dump
    };
    let pending = dump().await; // mã đang chờ: có băm, không có dạng rõ
    assert!(pending.contains("code_hash"), "{pending}");
    let (tok, acc) = env.email_login(email).await; // dùng mã mới
    let _ = env.me(&tok).await;
    let log = logs();
    assert!(log.contains(REQ), "log phải có request log để phép kiểm có nghĩa");
    for secret in [email, "bi.mat.xyz", code.as_str(), tok.as_str(), "Mã đăng nhập", acc.as_str()] {
        assert!(!log.contains(secret), "log lộ: {secret}");
    }
    let last = env.last_code();
    let dump = pending + &dump().await;
    assert!(dump.contains("provider"), "{dump}");
    for secret in ["bi.mat.xyz", "example.com", last.as_str()] {
        assert!(!dump.contains(secret), "Mongo lộ: {secret}");
    }
    env.cleanup().await;
}

// AC-69 (a, b, c)
#[tokio::test]
async fn providers_are_isolated() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let email = "nguoi@example.com";
    let (te, ae) = env.email_login(email).await;
    // Apple có sub trùng đúng chuỗi email: vẫn là tài khoản riêng
    let (ta, aa) = env.login_sub(email).await;
    let (_, ab) = env.login_sub("sub-khac").await;
    assert!(ae != aa && aa != ab && ae != ab);
    assert_eq!(env.push(&te, &[intake("i1", "m1", "2026-12-01", "sang")]).await.0, 200);
    assert!(env.pull(&ta, None).await.0.is_empty());
    assert_err(&env.get_rec(&ta, "intake_record", "i1").await, 404, "not_found");
    assert_eq!(env.get_rec(&te, "intake_record", "i1").await.0, 200);
    env.cleanup().await;
}

// AC-69 (d): tài khoản Apple dạng GĐ1/2 ({apple_sub}, chỉ mục duy nhất apple_sub) giữ nguyên account id và dữ liệu
#[tokio::test]
async fn legacy_apple_account_survives_migration() {
    let db_name = format!("test_{}", uniq());
    let name = db_name.clone();
    let env = Env::start_cfg(&mongo_uri(), move |c| c.mongo_db = name).await;
    let (t, acc) = env.login_sub("legacy-sub").await;
    assert_eq!(env.push(&t, &[intake("i1", "m1", "2026-12-01", "sang"), med("m1", 10)]).await.0, 200);

    // Đưa kho về dạng GĐ1/2: bỏ provider/ident, chỉ có apple_sub và chỉ mục duy nhất cũ.
    let db = mongodb::Client::with_uri_str(mongo_uri()).await.unwrap().database(&db_name);
    let accounts = db.collection::<mongodb::bson::Document>("accounts");
    accounts.update_many(doc! {}, doc! {"$unset": {"provider": "", "ident": ""}, "$set": {"apple_sub": "legacy-sub"}}).await.unwrap();
    accounts.drop_index("provider_1_ident_1").await.unwrap();
    accounts
        .create_index(mongodb::IndexModel::builder().keys(doc! {"apple_sub": 1}).options(mongodb::options::IndexOptions::builder().unique(true).build()).build())
        .await
        .unwrap();

    // Backend mới khởi động trên kho cũ (hai lần, chạy lại phải vô hại).
    for _ in 0..2 {
        let name = db_name.clone();
        let env2 = Env::start_cfg(&mongo_uri(), move |c| {
            c.mongo_db = name;
            no_limits(c);
        })
        .await;
        let (t2, acc2) = env2.login_sub("legacy-sub").await;
        assert_eq!(acc2, acc, "account id đổi sau khi nâng cấp");
        let (all, _) = env2.pull(&t2, None).await;
        assert_eq!((live_ids(&all, "intake_record"), live_ids(&all, "medication")), (vec!["i1".to_string()], vec!["m1".to_string()]));
        // tài khoản mới (Apple khác, Email) tạo được dù chỉ mục cũ từng tồn tại; không gộp
        let (_, other) = env2.login_sub("another-sub").await;
        let (_, mail) = env2.email_login("legacy-sub@example.com").await;
        assert!(other != acc && mail != acc && other != mail);
    }
    env.cleanup().await;
}

// Cấu hình (AC-56, 62, 63, AC-65, Q-24)
#[test]
fn config_otp_and_smtp() {
    let c = cfg_of(&[]).unwrap();
    assert_eq!((c.otp_ttl.as_secs(), c.otp_max_attempts, c.otp_resend.as_secs(), c.otp_max_per_hour), (600, 5, 60, 5));
    assert!(c.smtp.is_none());
    assert_eq!((c.otp_max_per_ip_hour, c.client_ip_header), (30, None));
    assert!(cfg_of(&[("OTP_MAX_PER_IP_HOUR", "0")]).is_err());
    let c = cfg_of(&[("OTP_TTL_SECONDS", "3"), ("OTP_MAX_ATTEMPTS", "2"), ("OTP_RESEND_SECONDS", "0"), ("OTP_MAX_PER_HOUR", "9")]).unwrap();
    assert_eq!((c.otp_ttl.as_secs(), c.otp_max_attempts, c.otp_resend.as_secs(), c.otp_max_per_hour), (3, 2, 0, 9));
    for (k, bad) in [("OTP_TTL_SECONDS", "0"), ("OTP_MAX_ATTEMPTS", "0"), ("OTP_MAX_PER_HOUR", "0"), ("OTP_RESEND_SECONDS", "-1"), ("OTP_TTL_SECONDS", "x"), ("SMTP_PORT", "70000")] {
        assert!(cfg_of(&[("SMTP_HOST", "h"), ("EMAIL_PEPPER", "p"), (k, bad)]).is_err(), "{k}={bad}");
    }
    // SMTP: không mã hoá chỉ ở dev; thiếu pepper khi có SMTP ngoài dev bị từ chối
    let smtp = cfg_of(&[("APP_ENV", "dev"), ("SMTP_HOST", "127.0.0.1"), ("SMTP_PORT", "1025"), ("SMTP_TLS", "none")]).unwrap().smtp.unwrap();
    assert_eq!((smtp.host.as_str(), smtp.port, smtp.tls), ("127.0.0.1", 1025, medicine_backend::SmtpTls::None));
    assert!(cfg_of(&[("SMTP_HOST", "h"), ("EMAIL_PEPPER", "p"), ("SMTP_TLS", "none")]).unwrap_err().contains("SMTP_TLS"));
    assert!(cfg_of(&[("SMTP_HOST", "h")]).unwrap_err().contains("EMAIL_PEPPER"));
    assert_eq!(cfg_of(&[("SMTP_HOST", "h"), ("EMAIL_PEPPER", "p")]).unwrap().smtp.unwrap().tls, medicine_backend::SmtpTls::StartTls);
}

// ===== GĐ3: Google (AC-66, 67, 68) =====
impl Env {
    async fn raw_glogin(&self, body: &str) -> (u16, Value) {
        self.call(self.http.post(format!("{}/v1/auth/google", self.base)).body(body.to_string())).await
    }
    async fn glogin(&self, token: &str, nonce: &str) -> (u16, Value) {
        self.raw_glogin(&json!({"identity_token": token, "nonce": nonce}).to_string()).await
    }
    async fn glogin_sub(&self, sub: &str) -> (String, String) {
        let nonce = uniq();
        let (s, v) = self.glogin(&sign(K1.0, K1.1, &gclaims(sub, Some(&nonce))), &nonce).await;
        assert_eq!(s, 200, "{v}");
        (v["session_token"].as_str().unwrap().into(), v["account_id"].as_str().unwrap().into())
    }
}

fn gclaims(sub: &str, nonce: Option<&str>) -> Value {
    let mut c = json!({"iss": "https://accounts.google.com", "aud": GCID, "exp": now() + 600, "sub": sub});
    if let Some(n) = nonce {
        c["nonce"] = json!(n);
    }
    c
}

#[tokio::test]
async fn google_login_ok_accounts_per_sub_and_isolated_from_apple() {
    let env = Env::start().await;
    let nonce = uniq();
    // iss dạng không có https://, kèm email/azp thừa: bị bỏ qua
    let mut c = gclaims("g-sub-A", Some(&nonce));
    c["iss"] = json!("accounts.google.com");
    c["azp"] = json!("khac");
    c["email"] = json!("a@example.com");
    c["email_verified"] = json!(true);
    let (s, v) = env.glogin(&sign(K1.0, K1.1, &c), &nonce).await;
    assert_eq!(s, 200, "{v}");
    assert_eq!(v.as_object().unwrap().len(), 3);
    assert!(v["expires_at"].as_str().unwrap().ends_with('Z'));
    let (t1, a1) = (v["session_token"].as_str().unwrap().to_string(), v["account_id"].as_str().unwrap().to_string());
    let (t2, a2) = env.glogin_sub("g-sub-A").await;
    let (_, b) = env.glogin_sub("g-sub-B").await;
    assert_eq!(a1, a2);
    assert_ne!(a1, b);
    // cùng chuỗi sub nhưng là Apple: tài khoản riêng (AC-69a)
    let (_, apple) = env.login_sub("g-sub-A").await;
    assert_ne!(apple, a1);
    assert_eq!(env.me(&t1).await.1["account_id"], a1.as_str());
    assert_eq!(env.logout(&t1).await.0, 200);
    assert_err(&env.me(&t1).await, 401, "unauthorized");
    assert_eq!(env.me(&t2).await.0, 200);
    env.cleanup().await;
}

#[tokio::test]
async fn google_bad_bodies_are_400_even_without_client_id() {
    let bodies = ["", "{hỏng", "{}", r#"{"nonce":"n"}"#, r#"{"identity_token":"a.b.c"}"#, r#"{"identity_token":123,"nonce":"n"}"#,
        r#"{"identity_token":"abc","nonce":"n"}"#, r#"{"identity_token":"a.b","nonce":"n"}"#, r#"{"identity_token":"a.b.c.d","nonce":"n"}"#,
        r#"{"identity_token":"a.b.c","nonce":""}"#];
    for no_id in [false, true] {
        let env = Env::start_cfg(&mongo_uri(), |c| {
            if no_id {
                c.google_client_id = None
            }
        })
        .await;
        for body in bodies {
            assert_err(&env.raw_glogin(body).await, 400, "invalid_request");
        }
        env.cleanup().await;
    }
}

#[tokio::test]
async fn google_bad_tokens_are_401_invalid_token_and_single_use() {
    let env = Env::start().await;
    let n = "nonce-g";
    let good = |f: &dyn Fn(&mut Value)| {
        let mut c = gclaims("g-x", Some(n));
        f(&mut c);
        sign(K1.0, K1.1, &c)
    };
    let cases: Vec<(&str, String, &str)> = vec![
        ("rác a.b.c", "a.b.c".into(), n),
        ("sai chữ ký", sign(K1.0, EVIL_PEM, &gclaims("g-x", Some(n))), n),
        ("sai aud", good(&|c| c["aud"] = json!("khac.apps.googleusercontent.com")), n),
        ("aud dạng mảng", good(&|c| c["aud"] = json!([GCID])), n),
        ("sai iss", good(&|c| c["iss"] = json!("https://evil.example")), n),
        ("iss của Apple", good(&|c| c["iss"] = json!("https://appleid.apple.com")), n),
        ("hết hạn", good(&|c| c["exp"] = json!(now() - 1)), n),
        ("thiếu sub", good(&|c| { c.as_object_mut().unwrap().remove("sub"); }), n),
        ("sub rỗng", good(&|c| c["sub"] = json!("")), n),
        ("thiếu nonce trong token", good(&|c| { c.as_object_mut().unwrap().remove("nonce"); }), n),
        ("nonce lệch", good(&|_| {}), "nonce-khac"),
        ("token Apple", sign(K1.0, K1.1, &claims("g-x", Some(n))), n),
    ];
    for (name, token, nonce) in cases {
        let r = env.glogin(&token, nonce).await;
        assert_eq!((r.0, r.1["error"]["code"].as_str()), (401, Some("invalid_token")), "{name}: {}", r.1);
        assert!(r.1.get("session_token").is_none());
    }
    // token Google gửi tới endpoint Apple
    assert_err(&env.login(&good(&|_| {}), n).await, 401, "invalid_token");
    // không có gì bị tiêu: token hợp lệ vẫn vào được một lần, lần hai 401
    let tok = good(&|_| {});
    assert_eq!(env.glogin(&tok, n).await.0, 200);
    assert_err(&env.glogin(&tok, n).await, 401, "invalid_token");
    env.cleanup().await;
}

#[tokio::test]
async fn google_jwks_cache_rotation_outage_and_missing_client_id() {
    let env = Env::start().await;
    let hits = || env.gjwks.hits.load(Ordering::SeqCst);
    env.glogin_sub("g-68").await;
    env.glogin_sub("g-68").await;
    assert_eq!(hits(), 1); // lần sau dùng đệm
    assert_eq!(env.jwks.hits.load(Ordering::SeqCst), 0); // không đụng JWKS Apple

    let n = uniq();
    let unknown = sign("khong-co", EVIL_PEM, &gclaims("g-68", Some(&n)));
    assert_err(&env.glogin(&unknown, &n).await, 401, "invalid_token");
    assert_eq!(hits(), 2); // kid lạ: tải lại đúng một lần

    env.gjwks.fail.store(true, Ordering::SeqCst);
    env.glogin_sub("g-68").await; // kid đã biết vẫn vào được khi mất mạng
    let r = env.glogin(&unknown, &n).await;
    assert_err(&r, 503, "google_unavailable");
    assert!(r.1.get("session_token").is_none());
    env.gjwks.fail.store(false, Ordering::SeqCst);

    *env.gjwks.keys.lock().unwrap() = vec![(K2.0, K2.2)]; // xoay khoá
    let n = uniq();
    assert_eq!(env.glogin(&sign(K2.0, K2.1, &gclaims("g-68", Some(&n))), &n).await.0, 200);
    env.cleanup().await;

    // chưa có khoá đệm + JWKS hỏng: 503, token chưa bị tiêu
    let env = Env::start().await;
    env.gjwks.fail.store(true, Ordering::SeqCst);
    let n = uniq();
    let tok = sign(K1.0, K1.1, &gclaims("g-68b", Some(&n)));
    assert_err(&env.glogin(&tok, &n).await, 503, "google_unavailable");
    env.gjwks.fail.store(false, Ordering::SeqCst);
    assert_eq!(env.glogin(&tok, &n).await.0, 200);
    env.cleanup().await;

    // chưa đặt client ID: 503 google_unavailable, backend sống, Apple không ảnh hưởng
    let env = Env::start_cfg(&mongo_uri(), |c| c.google_client_id = None).await;
    let n = uniq();
    let r = env.glogin(&sign(K1.0, K1.1, &gclaims("g-68c", Some(&n))), &n).await;
    assert_err(&r, 503, "google_unavailable");
    env.login_sub("g-68c").await;
    env.cleanup().await;
}

#[test]
fn config_google() {
    const O: (&str, &str) = ("GOOGLE_JWKS_URL", "http://127.0.0.1:9/keys");
    assert_eq!(GOOGLE_JWKS_URL, "https://www.googleapis.com/oauth2/v3/certs");
    let c = cfg_of(&[]).unwrap();
    assert_eq!((c.google_jwks_url.as_str(), c.google_client_id), (GOOGLE_JWKS_URL, None));
    assert_eq!(cfg_of(&[("GOOGLE_CLIENT_ID", "id")]).unwrap().google_client_id.as_deref(), Some("id"));
    assert_eq!(cfg_of(&[("APP_ENV", "dev"), O]).unwrap().google_jwks_url, O.1);
    assert!(cfg_of(&[O]).unwrap_err().contains("GOOGLE_JWKS_URL"));
    assert!(cfg_of(&[("APP_ENV", "prod"), O]).unwrap_err().contains("GOOGLE_JWKS_URL"));
}

#[tokio::test]
async fn google_logs_do_not_contain_tokens_or_sub() {
    let env = Env::start().await;
    let n = uniq();
    let idt = sign(K1.0, K1.1, &gclaims("g-sub-secret-64", Some(&n)));
    let (_, v) = env.glogin(&idt, &n).await;
    let session = v["session_token"].as_str().unwrap().to_string();
    let bad = sign(K1.0, EVIL_PEM, &gclaims("g-sub-secret-64", Some(&n)));
    let _ = env.glogin(&bad, &n).await;
    let _ = env.glogin(&idt, &n).await;
    let _ = env.me(&session).await;
    let log = logs();
    assert!(log.contains("/v1/auth/google"));
    for secret in [idt.as_str(), bad.as_str(), n.as_str(), session.as_str(), "g-sub-secret-64"] {
        assert!(!log.contains(secret), "log lộ: {secret}");
    }
    env.cleanup().await;
}

// ===== GĐ4/GĐ5: xoá tài khoản, người thân (AC-94, 95, 109, 110, 112, 113, 115, 116, 119) =====
const INV: &str = "/v1/invites";

impl Env {
    async fn send(&self, method: reqwest::Method, path: &str, token: Option<&str>, body: Option<Value>) -> (u16, Value) {
        let mut r = self.http.request(method, format!("{}{path}", self.base));
        if let Some(t) = token {
            r = r.bearer_auth(t);
        }
        if let Some(b) = body {
            r = r.body(b.to_string());
        }
        self.call(r).await
    }
    async fn delete_me(&self, t: &str) -> (u16, Value) {
        self.send(reqwest::Method::DELETE, "/v1/me", Some(t), None).await
    }
    async fn invite(&self, t: &str) -> String {
        let (s, v) = self.send(reqwest::Method::POST, INV, Some(t), None).await;
        assert_eq!(s, 200, "{v}");
        v["code"].as_str().unwrap().into()
    }
    async fn redeem(&self, t: &str, code: &str, name: &str) -> (u16, Value) {
        self.send(reqwest::Method::POST, "/v1/invites/redeem", Some(t), Some(json!({"code": code, "name": name}))).await
    }
    async fn link(&self, owner: &str, viewer: &str) -> String {
        let code = self.invite(owner).await;
        let (s, v) = self.redeem(viewer, &code, "Mẹ").await;
        assert_eq!(s, 200, "{v}");
        v["id"].as_str().unwrap().into()
    }
    async fn links(&self, t: &str) -> Value {
        let (s, v) = self.send(reqwest::Method::GET, "/v1/links", Some(t), None).await;
        assert_eq!(s, 200, "{v}");
        v
    }
    async fn view(&self, t: &str, id: &str) -> (u16, Value) {
        self.send(reqwest::Method::GET, &format!("/v1/links/{id}/data"), Some(t), None).await
    }
    async fn unlink(&self, t: &str, id: &str) -> (u16, Value) {
        self.send(reqwest::Method::DELETE, &format!("/v1/links/{id}"), Some(t), None).await
    }
    async fn checkpoint(&self, t: &str, tz: &str, pending: u64) -> (u16, Value) {
        self.checkpoint_dev(t, "may-chinh", tz, pending, None).await
    }
    async fn checkpoint_dev(&self, t: &str, device: &str, tz: &str, pending: u64, dose: Option<&str>) -> (u16, Value) {
        let body = json!({"device_id": device, "time_zone": tz, "pending_changes": pending, "last_dose_at": dose});
        self.send(reqwest::Method::POST, "/v1/sync/checkpoint", Some(t), Some(body)).await
    }
    async fn mongo(&self) -> mongodb::Database {
        mongodb::Client::with_uri_str(mongo_uri()).await.unwrap().database(&self.db)
    }
    /// Số tài liệu còn dính tới một tài khoản ở mọi collection (bộ đếm giới hạn cố ý không tính).
    async fn traces(&self, account: &str) -> u64 {
        let db = self.mongo().await;
        let oid = mongodb::bson::oid::ObjectId::parse_str(account).unwrap();
        let mut n = 0;
        for (c, f) in [
            ("accounts", doc! {"_id": oid}),
            ("sessions", doc! {"account_id": account}),
            ("records", doc! {"account_id": account}),
            ("counters", doc! {"_id": account}),
            ("sync_state", doc! {"_id": account}),
            ("invites", doc! {"_id": account}),
            ("links", doc! {"$or": [{"owner_id": account}, {"viewer_id": account}]}),
        ] {
            n += db.collection::<mongodb::bson::Document>(c).count_documents(f).await.unwrap();
        }
        n
    }
}

/// Dựng đủ loại dữ liệu cho `t`: bản ghi, ảnh, bia mộ, checkpoint, mã mời, liên kết hai chiều.
async fn populate(env: &Env, t: &str, other: &str) {
    let mut m = med("m1", 10);
    m["data"]["photo"] = json!("QU5I");
    assert_eq!(env.push(t, &[m, tomb("medication", "gone")]).await.0, 200);
    assert_eq!(env.checkpoint(t, "Asia/Ho_Chi_Minh", 0).await.0, 200);
    env.link(t, other).await;
    env.link(other, t).await;
    env.invite(t).await;
}

// AC-94
#[tokio::test]
async fn delete_account_removes_everything_and_only_that_account() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let (t1, a) = env.email_login("chu@example.com").await;
    let (t2, _) = env.email_login("chu@example.com").await;
    let (other, b) = env.login_sub("other").await;
    assert_eq!(env.push(&other, &[med("keep", 5)]).await.0, 200);
    populate(&env, &t1, &other).await;
    let pending_code = env.code_for("chu@example.com").await;

    assert_err(&env.send(reqwest::Method::DELETE, "/v1/me", None, None).await, 401, "unauthorized");
    assert_eq!(env.delete_me(&t1).await.0, 200);
    assert_eq!(env.traces(&a).await, 0);
    assert_err(&env.verify("chu@example.com", &pending_code).await, 401, "otp_expired");
    for t in [&t1, &t2] {
        assert_err(&env.me(t).await, 401, "unauthorized");
        assert_err(&env.delete_me(t).await, 401, "unauthorized");
        assert_err(&env.push(t, &[med("x", 1)]).await, 401, "unauthorized");
    }
    assert_eq!(env.pull(&other, None).await.0.len(), 1);
    assert_eq!(env.me(&other).await.1["account_id"], b.as_str());
    assert_eq!(env.links(&other).await, json!({"viewers": [], "watching": []}));

    let (fresh, new_id) = env.email_login("chu@example.com").await;
    assert_ne!(new_id, a);
    assert!(env.pull(&fresh, None).await.0.is_empty());
    env.cleanup().await;
}

// AC-62, 63, 110: xoá tài khoản rồi đăng nhập lại không đặt lại được giới hạn.
#[tokio::test]
async fn rate_limits_survive_account_deletion() {
    let env = Env::start().await;
    let (owner, _) = env.login_sub("keep-owner").await;
    let (v, old) = env.login_sub("keep-viewer").await;
    let code = env.invite(&owner).await;
    for _ in 0..5 {
        assert_err(&env.redeem(&v, "sai", "x").await, 400, "invite_invalid");
    }
    assert_eq!(env.delete_me(&v).await.0, 200);
    let (v, new) = env.login_sub("keep-viewer").await;
    assert_ne!(new, old);
    assert_err(&env.redeem(&v, &code, "x").await, 429, "rate_limited");

    let (t, _) = env.email_login("gioihan@example.com").await;
    assert_eq!(env.delete_me(&t).await.0, 200);
    assert_err(&env.send_code("gioihan@example.com").await.into_pair(), 429, "rate_limited");
    env.cleanup().await;
}

// AC-95: lỗi giữa chừng (collection bị thay bằng view nên lệnh xoá thất bại), gọi lại cùng token.
#[tokio::test]
async fn delete_account_is_retryable_after_mid_way_failure() {
    let env = Env::start().await;
    for broken in ["records", "counters"] {
        let (t, a) = env.login_sub(&format!("retry-{broken}")).await;
        let (other, _) = env.login_sub("retry-other").await;
        populate(&env, &t, &other).await;
        let db = env.mongo().await;
        let admin = db.client().database("admin");
        let (ns, bak) = (format!("{}.{broken}", env.db), format!("{}.{broken}_bak", env.db));
        admin.run_command(doc! {"renameCollection": &ns, "to": &bak}).await.unwrap();
        db.run_command(doc! {"create": broken, "viewOn": "nothing", "pipeline": []}).await.unwrap();
        assert_err(&env.delete_me(&t).await, 503, "db_unavailable");
        db.collection::<mongodb::bson::Document>(broken).drop().await.unwrap();
        admin.run_command(doc! {"renameCollection": &bak, "to": &ns}).await.unwrap();
        assert!(env.traces(&a).await > 0);
        // Không được còn tài khoản sống với kho đã mất: app phải nhận 401 để đẩy lại toàn bộ vào tài khoản mới.
        assert_err(&env.push(&t, &[med("sau-loi", 1)]).await, 401, "unauthorized");
        assert_eq!(env.delete_me(&t).await.0, 200, "{broken}");
        assert_eq!(env.traces(&a).await, 0, "{broken}");
    }
    env.cleanup().await;
}

// Xoá lỗi giữa chừng rồi không gọi lại: lần khởi động sau dọn phần mồ côi, không đụng tài khoản sống.
#[tokio::test]
async fn orphaned_records_are_purged() {
    let env = Env::start().await;
    let (t, _) = env.login_sub("song").await;
    assert_eq!(env.push(&t, &[med("m1", 1)]).await.0, 200);
    let ghost = mongodb::bson::oid::ObjectId::new().to_hex();
    let records = env.mongo().await.collection::<mongodb::bson::Document>("records");
    records.insert_one(doc! {"account_id": &ghost, "kind": "medication", "id": "x", "seq": 1i64}).await.unwrap();
    assert!(medicine_backend::purge_orphans(&env.state).await.is_ok());
    assert_eq!(env.traces(&ghost).await, 0);
    assert_eq!(env.pull(&t, None).await.0.len(), 1);
    env.cleanup().await;
}

// Nội dung giống toán tử Mongo: hoặc từ chối, hoặc lưu đúng; không được báo 200 mà bỏ mất.
#[tokio::test]
async fn operator_like_data_is_not_a_filter() {
    let env = Env::start().await;
    let (t, _) = env.login_sub("toan-tu").await;
    let course = |data: Value| json!({"kind": "course", "id": "c1", "data": data});
    assert_eq!(env.push(&t, &[course(json!({"autoClosed": false}))]).await.0, 200);
    let (status, _) = env.push(&t, &[course(json!({"$ne": 1}))]).await;
    let stored = env.get_rec(&t, "course", "c1").await.1;
    assert!(status != 200 || stored["data"].get("$ne").is_some(), "{status} {stored}");
    env.cleanup().await;
}

// AC-94: đẩy, checkpoint, tạo mã chạy đua với xoá không để lại dữ liệu mồ côi; đăng nhập đua không nhận phiên chết.
#[tokio::test]
async fn delete_account_racing_writes_leaves_nothing() {
    let env = Env::start().await;
    for round in 0..5 {
        let sub = format!("race-{round}");
        let (t, a) = env.login_sub(&sub).await;
        let changes: Vec<Value> = (0..30).map(|i| med(&format!("m{i}"), 1)).collect();
        assert_eq!(env.push(&t, &changes[..1]).await.0, 200);
        let (p1, p2, c, i, d, login) = tokio::join!(
            env.push(&t, &changes),
            env.push(&t, &changes[5..]),
            env.checkpoint(&t, "UTC", 0),
            env.send(reqwest::Method::POST, INV, Some(&t), None),
            env.delete_me(&t),
            env.login_sub(&sub),
        );
        assert_eq!(d.0, 200);
        for r in [p1, p2, c, i] {
            assert!(r.0 == 200 || r.0 == 401, "{r:?}");
        }
        let (t2, a2) = login;
        if a2 == a {
            // Đăng nhập xong trước khi xoá: phiên đó cũng bị thu hồi.
            assert_err(&env.me(&t2).await, 401, "unauthorized");
        } else {
            assert_eq!(env.me(&t2).await.0, 200);
        }
        assert_eq!(env.traces(&a).await, 0, "vòng {round}");
    }
    env.cleanup().await;
}

// AC-109, 111
#[tokio::test]
async fn invite_codes_are_single_use_replaced_expiring_and_indistinguishable() {
    let env = Env::start_cfg(&mongo_uri(), no_limits).await;
    let (owner, owner_id) = env.login_sub("inv-owner-9876").await;
    let (v1, _) = env.email_login("viewer@example.com").await;
    let (v2, _) = env.login_sub("inv-viewer-1234").await;

    let (s, v) = env.send(reqwest::Method::POST, INV, Some(&owner), None).await;
    assert_eq!(s, 200);
    let first = v["code"].as_str().unwrap().to_string();
    assert!(first.len() == 8 && first.bytes().all(|b| b.is_ascii_digit()));
    let invites = env.mongo().await.collection::<mongodb::bson::Document>("invites");
    let stored = invites.find_one(doc! {"_id": &owner_id}).await.unwrap().unwrap();
    assert!(!format!("{stored:?}").contains(&first), "mã phải lưu dạng băm");
    let ttl = stored.get_datetime("expires_at").unwrap().timestamp_millis() - mongodb::bson::DateTime::now().timestamp_millis();
    assert!((890_000..=900_000).contains(&ttl), "{ttl}");

    let second = env.invite(&owner).await;
    let replaced = env.redeem(&v1, &first, "Mẹ").await;
    assert_err(&replaced, 400, "invite_invalid");
    assert_err(&env.redeem(&owner, &second, "Tôi").await, 409, "own_invite");
    for name in ["", "   ", &"a".repeat(31)] {
        assert_err(&env.redeem(&v1, &second, name).await, 400, "invalid_request");
    }
    let ok = env.redeem(&v1, &second, &"ă".repeat(30)).await;
    assert_eq!(ok.0, 200, "{}", ok.1);
    assert_eq!(env.redeem(&v2, &second, "Mẹ").await, replaced); // đã dùng
    let third = env.invite(&owner).await;
    invites.update_one(doc! {"_id": &owner_id}, doc! {"$set": {"expires_at": mongodb::bson::DateTime::from_millis(1)}}).await.unwrap();
    assert_eq!(env.redeem(&v2, &third, "Mẹ").await, replaced); // hết hạn
    assert_eq!(env.redeem(&v2, "00000000x", "Mẹ").await, replaced); // không tồn tại
    assert_eq!(env.links(&v2).await["watching"], json!([]));

    // Hai phía: chủ thấy tài khoản che bớt, không thấy tên gọi; người xem thấy tên gọi.
    env.link(&owner, &v2).await;
    let l = env.links(&owner).await;
    assert_eq!(l["viewers"][0]["provider"], "email");
    assert!(l["viewers"][0]["account_label"].is_null());
    assert_eq!(l["viewers"][1]["account_label"], "····1234");
    assert!(l["viewers"][0]["linked_at"].is_string() && l["viewers"][0].get("name").is_none());
    assert_eq!(env.links(&v2).await["watching"][0]["name"], "Mẹ");
    assert!(env.links(&v2).await["watching"][0].get("account_label").is_none());
    assert!(!logs().contains(&second) && !logs().contains(&"ă".repeat(30)));
    env.cleanup().await;
}

// AC-109: một mã, nhiều người nhập cùng lúc, chỉ một người được.
#[tokio::test]
async fn one_code_cannot_be_redeemed_twice_concurrently() {
    let env = Env::start().await;
    let (owner, _) = env.login_sub("once-owner").await;
    let (a, _) = env.login_sub("once-a").await;
    let (b, _) = env.login_sub("once-b").await;
    let (c, _) = env.login_sub("once-c").await;
    let code = env.invite(&owner).await;
    let r = tokio::join!(env.redeem(&a, &code, "x"), env.redeem(&b, &code, "x"), env.redeem(&c, &code, "x"));
    assert_eq!([r.0.0, r.1.0, r.2.0].iter().filter(|s| **s == 200).count(), 1);
    assert_eq!(env.links(&owner).await["viewers"].as_array().unwrap().len(), 1);
    env.cleanup().await;
}

// AC-110
#[tokio::test]
async fn five_wrong_codes_then_429_even_with_the_right_one() {
    let env = Env::start().await;
    let (owner, _) = env.login_sub("rl-owner").await;
    let (v, _) = env.login_sub("rl-viewer").await;
    let (v2, _) = env.login_sub("rl-viewer2").await;
    let code = env.invite(&owner).await;
    // Đồng thời: đúng 5 lần được tính, phần còn lại bị chặn.
    let r = tokio::join!(
        env.redeem(&v, "a", "x"), env.redeem(&v, "b", "x"), env.redeem(&v, "c", "x"), env.redeem(&v, "d", "x"),
        env.redeem(&v, "e", "x"), env.redeem(&v, "f", "x"), env.redeem(&v, "g", "x"),
    );
    let statuses = [r.0.0, r.1.0, r.2.0, r.3.0, r.4.0, r.5.0, r.6.0];
    assert_eq!(statuses.iter().filter(|s| **s == 400).count(), 5, "{statuses:?}");
    assert_eq!(statuses.iter().filter(|s| **s == 429).count(), 2);
    let resp = env.http.post(format!("{}/v1/invites/redeem", env.base)).bearer_auth(&v).body(json!({"code": code, "name": "x"}).to_string()).send().await.unwrap();
    assert_eq!(resp.status().as_u16(), 429);
    let retry: u64 = resp.headers()["retry-after"].to_str().unwrap().parse().unwrap();
    assert!((890..=900).contains(&retry), "{retry}");
    assert_eq!(resp.json::<Value>().await.unwrap()["error"]["code"], "rate_limited");
    // Tài khoản khác không bị ảnh hưởng; hết cửa sổ thì dùng lại được.
    assert_err(&env.redeem(&v2, "a", "x").await, 400, "invite_invalid");
    env.mongo().await.collection::<mongodb::bson::Document>("invite_fails")
        .update_many(doc! {}, doc! {"$set": {"at": [1_i64, 2, 3, 4, 5]}}).await.unwrap();
    assert_eq!(env.redeem(&v, &code, "x").await.0, 200);
    env.cleanup().await;
}

// AC-112
#[tokio::test]
async fn at_most_five_viewers_even_concurrently_and_no_duplicate_link() {
    let env = Env::start().await;
    let (owner, _) = env.login_sub("max-owner").await;
    let mut viewers = vec![];
    for i in 0..8 {
        viewers.push(env.login_sub(&format!("max-{i}")).await.0);
    }
    let first = env.link(&owner, &viewers[0]).await;
    assert_eq!(env.link(&owner, &viewers[0]).await, first);
    assert_eq!(env.links(&owner).await["viewers"].as_array().unwrap().len(), 1);
    for v in &viewers[1..4] {
        env.link(&owner, v).await;
    }
    // Còn một chỗ, ba người nhập cùng một mã lúc đó: chỉ một người vào được.
    let code = env.invite(&owner).await;
    let r = tokio::join!(env.redeem(&viewers[4], &code, "x"), env.redeem(&viewers[5], &code, "x"), env.redeem(&viewers[6], &code, "x"));
    assert_eq!([r.0.0, r.1.0, r.2.0].iter().filter(|s| **s == 200).count(), 1);
    assert_eq!(env.links(&owner).await["viewers"].as_array().unwrap().len(), 5);
    let code = env.invite(&owner).await;
    assert_err(&env.redeem(&viewers[7], &code, "x").await, 409, "viewer_limit");
    // Người đã liên kết nhập mã mới vẫn được khi đã đủ 5.
    assert_eq!(env.redeem(&viewers[0], &code, "Bà").await.0, 200);
    assert_eq!(env.links(&owner).await["viewers"].as_array().unwrap().len(), 5);
    env.cleanup().await;
}

/// Giây kể từ 2001 (cách app mã hoá ngày giờ), lùi `days` ngày.
fn app_date(days: i64) -> f64 {
    (now() as i64 - 978_307_200 - days * 86_400) as f64
}
fn day_back(days: i64) -> String {
    let t = mongodb::bson::DateTime::from_millis((now() as i64 - days * 86_400) * 1000);
    t.try_to_rfc3339_string().unwrap()[..10].into()
}

// AC-113, 114 (phần server), 119, gỡ liên kết
#[tokio::test]
async fn viewer_reads_only_needed_data_and_cannot_touch_it() {
    let env = Env::start().await;
    let (owner, owner_id) = env.login_sub("view-owner").await;
    let (viewer, _) = env.login_sub("view-viewer").await;
    let (stranger, _) = env.login_sub("view-stranger").await;
    let course = |id: &str, end: Option<f64>| rec("course", id, json!({"startDate": app_date(100), "endDate": end, "note": "ghi-chu-rieng", "rating": 3}));
    let medication = |id: &str, c: &str| rec("medication", id, json!({"courseID": c, "name": id, "photo": "QU5I", "totalPills": 100, "slotDoses": {"sang": 2}, "startDate": app_date(100), "spacingMinHours": 4.0}));
    let taken = |id: &str, med: &str, back: i64| rec("intake_record", id, json!({"medID": med, "dayID": day_back(back), "slotRaw": "sang", "takenAt": app_date(back), "pills": 2}));
    assert_eq!(env.push(&owner, &[
        rec("prescription", "p1", json!({"name": "ten-nhom-benh", "person": "Bà Lan"})),
        course("open", None), course("recent", Some(app_date(3))), course("old", Some(app_date(30))),
        // AC-114: "open" là đợt "Dùng lại" (có `plannedDoses`); "recent" thì không.
        rec("course", "open", json!({"prescriptionID": "p1", "startDate": app_date(100), "endDate": null, "plannedDoses": 14, "note": "ghi-chu-rieng", "rating": 3})),
        medication("A", "open"), medication("B", "recent"), medication("C", "old"), medication("orphan", "none"),
        // AC-132: A đã đổi cữ (có lịch cũ); B là dữ liệu cũ không có trường này.
        rec("medication", "A", json!({"courseID": "open", "name": "A", "photo": "QU5I", "totalPills": 100, "slotDoses": {"sang": 2}, "pastDoses": [{"until": app_date(3), "slotDoses": {"toi": 1}}], "startDate": app_date(100), "spacingMinHours": 4.0})),
        taken("i-old1", "A", 40), taken("i-old2", "A", 9), taken("i-new", "A", 1), taken("i-c", "C", 40), taken("i-del", "A", 50),
        tomb("intake_record", "i-del"),
        rec("skip_record", "k1", json!({"dayID": day_back(2), "slotRaw": "toi", "at": 1.0})),
        rec("skip_record", "k0", json!({"dayID": day_back(20), "slotRaw": "toi", "at": 1.0})),
        rec("dose_snooze", "z1", json!({"dayID": day_back(0), "slotRaw": "sang", "until": app_date(0)})),
        rec("care_record", "c1", json!({"typeRaw": "card", "at": 1.0, "payload": "RIENG_TU"})),
        rec("slot_times", "slot_times", json!({"sang": {"hour": 7, "minute": 0}, "trua": {"hour": 12, "minute": 0}, "toi": {"hour": 19, "minute": 0}})),
    ]).await.0, 200);
    // `i-del` đã đẩy trước bia mộ trong cùng lô nên bị xoá: không được cộng vào số viên đã uống.
    let id = env.link(&owner, &viewer).await;
    let before = env.pull(&owner, None).await;

    let (s, v) = env.view(&viewer, &id).await;
    assert_eq!(s, 200, "{v}");
    let mut meds = v["meds"].as_array().unwrap().clone();
    meds.sort_by_key(|m| m["id"].as_str().unwrap().to_string());
    assert_eq!(meds.len(), 2, "{v}");
    let mut keys: Vec<&String> = meds[0].as_object().unwrap().keys().collect();
    keys.sort();
    assert_eq!(keys, ["courseID", "id", "name", "pastDoses", "person", "pillsTakenBefore", "plannedDoses", "slotDoses", "startDate", "totalPills"]);
    assert_eq!(meds[0]["plannedDoses"], 14);
    // AC-180: tên người uống, lấy qua nhóm thuốc của đợt; thuốc của chủ máy thì vắng.
    assert_eq!(meds[0]["person"], "Bà Lan");
    assert!(meds[1].get("person").is_none());
    assert!(meds[1].get("plannedDoses").is_none());
    assert!(meds[0]["pastDoses"][0]["until"].is_number());
    assert_eq!(meds[0]["pastDoses"][0]["slotDoses"], json!({"toi": 1}));
    assert!(meds[1].get("pastDoses").is_none());
    assert_eq!((meds[0]["id"].as_str(), meds[0]["pillsTakenBefore"].as_i64()), (Some("A"), Some(4)));
    assert!(meds[1]["endDate"].is_number());
    assert_eq!(v["intakes"].as_array().unwrap().len(), 1);
    assert_eq!(v["skips"], json!([{"dayID": day_back(2), "slotRaw": "toi"}]));
    assert_eq!(v["snoozes"].as_array().unwrap().len(), 1);
    assert_eq!(v["slot_times"]["sang"], json!({"hour": 7, "minute": 0}));
    assert!(!v.to_string().contains("RIENG_TU"), "sổ sức khoẻ không được lộ cho người thân");
    assert_eq!(v["window_start"], day_back(7).as_str());
    let text = v.to_string();
    for leak in ["QU5I", "photo", "ghi-chu-rieng", "rating", "ten-nhom-benh", owner.as_str(), owner_id.as_str(), "account_id"] {
        assert!(!text.contains(leak), "lộ: {leak}");
    }

    // Không liên kết (kể cả chính chủ, id lạ, id rác): cùng một 404.
    let missing = env.view(&viewer, "000000000000000000000000").await;
    assert_err(&missing, 404, "not_found");
    for r in [env.view(&stranger, &id).await, env.view(&owner, &id).await, env.view(&viewer, "rac").await] {
        assert_eq!(r, missing);
    }
    assert_err(&env.send(reqwest::Method::GET, &format!("/v1/links/{id}/data"), None, None).await, 401, "unauthorized");
    // AC-113: mọi endpoint của người xem chỉ tác động kho của chính họ; endpoint xem chỉ có GET.
    for m in [reqwest::Method::POST, reqwest::Method::PUT, reqwest::Method::PATCH, reqwest::Method::DELETE] {
        let r = env.http.request(m, format!("{}/v1/links/{id}/data", env.base)).bearer_auth(&viewer).send().await.unwrap();
        assert_eq!(r.status().as_u16(), 405);
    }
    assert!(env.pull(&viewer, None).await.0.is_empty());
    assert_err(&env.get_rec(&viewer, "medication", "A").await, 404, "not_found");
    assert_eq!(env.push(&viewer, &[tomb("medication", "A"), med("B", 1)]).await.0, 200);
    assert_err(&env.unlink(&stranger, &id).await, 404, "not_found");
    assert_eq!(env.pull(&owner, None).await, before);

    // Gỡ từ phía chủ rồi từ phía người xem: mất quyền ngay ở lần gọi sau.
    for by_owner in [true, false] {
        let id = env.link(&owner, &viewer).await;
        assert_eq!(env.view(&viewer, &id).await.0, 200);
        assert_eq!(env.unlink(if by_owner { &owner } else { &viewer }, &id).await.0, 200);
        assert_eq!(env.view(&viewer, &id).await, missing);
        assert_eq!(env.links(&owner).await["viewers"], json!([]));
        assert_eq!(env.links(&viewer).await["watching"], json!([]));
    }
    env.cleanup().await;
}

// AC-115, 116 (phần server)
#[tokio::test]
async fn synced_at_moves_only_when_nothing_is_pending() {
    let env = Env::start().await;
    let (owner, _) = env.login_sub("cp-owner").await;
    let (viewer, _) = env.login_sub("cp-viewer").await;
    let id = env.link(&owner, &viewer).await;
    let v = env.view(&viewer, &id).await.1;
    assert!(v["synced_at"].is_null() && v["time_zone"].is_null() && v["slot_times"].is_null());
    assert_eq!(env.checkpoint(&owner, "Asia/Ho_Chi_Minh", 2).await, (200, json!({"synced_at": null})));
    let done = env.checkpoint(&owner, "Asia/Ho_Chi_Minh", 0).await.1["synced_at"].clone();
    assert!(done.is_string());
    tokio::time::sleep(Duration::from_millis(20)).await;
    assert_eq!(env.push(&owner, &[med("m", 1)]).await.0, 200);
    assert_eq!(env.checkpoint(&owner, "America/Argentina/Buenos_Aires", 1).await.1["synced_at"], done);
    let v = env.view(&viewer, &id).await.1;
    assert_eq!((&v["synced_at"], v["time_zone"].as_str()), (&done, Some("America/Argentina/Buenos_Aires")));
    for tz in ["", "a b", &"x".repeat(65)] {
        assert_err(&env.checkpoint(&owner, tz, 0).await, 400, "invalid_request");
    }
    let no_pending = env.send(reqwest::Method::POST, "/v1/sync/checkpoint", Some(&owner), Some(json!({"device_id": "d", "time_zone": "UTC"}))).await;
    assert_err(&no_pending, 400, "invalid_request");
    env.cleanup().await;
}

// AC-116: máy phụ đồng bộ sau giờ cữ không được che việc máy chính chưa đồng bộ.
#[tokio::test]
async fn synced_at_comes_from_the_device_that_records_doses() {
    let env = Env::start().await;
    let (owner, owner_id) = env.login_sub("dev-owner").await;
    let (viewer, _) = env.login_sub("dev-viewer").await;
    let id = env.link(&owner, &viewer).await;
    let seen = async || {
        let v = env.view(&viewer, &id).await.1;
        (v["synced_at"].clone(), v["time_zone"].clone())
    };
    let pause = || tokio::time::sleep(Duration::from_millis(20));

    // Chưa máy nào ghi liều: checkpoint mới nhất.
    env.checkpoint_dev(&owner, "ipad", "UTC", 0, None).await;
    pause().await;
    let first = env.checkpoint_dev(&owner, "phone", "Asia/Ho_Chi_Minh", 0, None).await.1["synced_at"].clone();
    assert_eq!(seen().await, (first, json!("Asia/Ho_Chi_Minh")));

    let phone = env.checkpoint_dev(&owner, "phone", "Asia/Ho_Chi_Minh", 0, Some("2026-01-02T01:00:00Z")).await.1["synced_at"].clone();
    pause().await;
    // Điện thoại mất mạng; iPad (không ghi liều, hoặc ghi từ lâu hơn) đồng bộ sau đó.
    for dose in [None, Some("2026-01-01T01:00:00Z")] {
        assert_ne!(env.checkpoint_dev(&owner, "ipad", "Europe/Paris", 0, dose).await.1["synced_at"], phone);
        assert_eq!(seen().await, (phone.clone(), json!("Asia/Ho_Chi_Minh")));
    }
    // Người khác dùng cùng device_id không đổi được gì.
    assert_eq!(env.checkpoint_dev(&viewer, "phone", "UTC", 0, Some("2026-06-01T00:00:00Z")).await.0, 200);
    assert_eq!(seen().await.0, phone);
    // Máy chính có mạng lại; gửi null không làm mất vai trò.
    pause().await;
    let again = env.checkpoint_dev(&owner, "phone", "Asia/Ho_Chi_Minh", 0, None).await.1["synced_at"].clone();
    assert_ne!(again, phone);
    assert_eq!(seen().await.0, again);

    // Giới hạn số máy, máy chính không bị đẩy ra.
    for i in 0..15 {
        env.checkpoint_dev(&owner, &format!("extra-{i}"), "UTC", 0, None).await;
    }
    let states = env.mongo().await.collection::<mongodb::bson::Document>("sync_state");
    let doc_of = states.find_one(doc! {"_id": &owner_id}).await.unwrap().unwrap();
    assert_eq!(doc_of.get_array("devices").unwrap().len(), 10);
    assert_eq!(seen().await.0, again);

    // Giờ máy chạy nhanh bị kẹp về giờ server.
    env.checkpoint_dev(&owner, "ipad", "UTC", 0, Some("2999-01-01T00:00:00Z")).await;
    pause().await;
    let newer = env.checkpoint_dev(&owner, "phone", "Asia/Ho_Chi_Minh", 0, Some("2998-01-01T00:00:00Z")).await.1["synced_at"].clone();
    assert_eq!(seen().await.0, newer);

    for (device, dose) in [("", None), (&"x".repeat(65)[..], None), ("phone", Some("hom-qua"))] {
        assert_err(&env.checkpoint_dev(&owner, device, "UTC", 0, dose).await, 400, "invalid_request");
    }
    assert_eq!(env.delete_me(&owner).await.0, 200);
    assert_eq!(states.count_documents(doc! {"_id": &owner_id}).await.unwrap(), 0);
    env.cleanup().await;
}
