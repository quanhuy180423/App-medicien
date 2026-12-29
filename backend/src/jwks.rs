use std::collections::HashMap;
use std::time::Duration;

use jsonwebtoken::{Algorithm, DecodingKey, Validation, decode, decode_header};
use serde::Deserialize;
use tokio::sync::{Mutex, RwLock};

pub struct Verified {
    pub sub: String,
    pub nonce: Option<String>,
    pub exp: u64,
}

pub enum VerifyError {
    /// Token không qua xác minh (401 invalid_token).
    Invalid,
    /// Không lấy được JWKS để kết luận (503 apple_keys_unavailable / google_unavailable).
    KeysUnavailable,
}

#[derive(Deserialize)]
struct Claims {
    sub: Option<String>,
    nonce: Option<String>,
    exp: u64,
    // `aud` phải là chuỗi: dạng mảng không giải mã được nên bị từ chối (AC-66). Giá trị do `Validation` kiểm.
    #[serde(rename = "aud")]
    _aud: Option<String>,
}

#[derive(Deserialize)]
struct JwkSet {
    keys: Vec<Jwk>,
}

#[derive(Deserialize)]
struct Jwk {
    kty: String,
    kid: Option<String>,
    n: Option<String>,
    e: Option<String>,
}

/// Xác minh ID token (Apple, Google) bằng JWKS có lưu đệm trong bộ nhớ.
pub struct JwksVerifier {
    url: String,
    validation: Validation,
    http: reqwest::Client,
    keys: RwLock<HashMap<String, DecodingKey>>,
    // Một lần tải lại tại một thời điểm; request đến sau thấy khoá mới thì khỏi tải nữa.
    fetch_lock: Mutex<()>,
}

impl JwksVerifier {
    pub fn new(url: String, issuers: &[&str], audience: &str) -> Self {
        let mut validation = Validation::new(Algorithm::RS256);
        validation.leeway = 0;
        validation.set_issuer(issuers);
        validation.set_audience(&[audience]);
        validation.set_required_spec_claims(&["exp", "iss", "aud"]);
        let http = reqwest::Client::builder().timeout(Duration::from_secs(5)).build().expect("reqwest client");
        Self { url, validation, http, keys: RwLock::default(), fetch_lock: Mutex::new(()) }
    }

    pub async fn verify(&self, token: &str) -> Result<Verified, VerifyError> {
        let header = decode_header(token).map_err(|_| VerifyError::Invalid)?;
        let kid = header.kid.ok_or(VerifyError::Invalid)?;
        if header.alg != Algorithm::RS256 {
            return Err(VerifyError::Invalid);
        }
        if !self.keys.read().await.contains_key(&kid) {
            self.reload_for(&kid).await?;
        }
        let keys = self.keys.read().await;
        // ponytail: kid lạ nào cũng gây một lần tải lại JWKS (không giới hạn tần suất); thêm throttle nếu bị lạm dụng.
        let key = keys.get(&kid).ok_or(VerifyError::Invalid)?;
        let data = decode::<Claims>(token, key, &self.validation).map_err(|_| VerifyError::Invalid)?;
        Ok(Verified { sub: data.claims.sub.unwrap_or_default(), nonce: data.claims.nonce, exp: data.claims.exp })
    }

    /// Tải lại JWKS đúng một lần cho `kid` chưa biết; lỗi tải thì không kết luận được.
    async fn reload_for(&self, kid: &str) -> Result<(), VerifyError> {
        let _guard = self.fetch_lock.lock().await;
        if self.keys.read().await.contains_key(kid) {
            return Ok(());
        }
        let fresh = self.fetch().await.map_err(|_| VerifyError::KeysUnavailable)?;
        *self.keys.write().await = fresh;
        Ok(())
    }

    async fn fetch(&self) -> Result<HashMap<String, DecodingKey>, ()> {
        let resp = self.http.get(&self.url).send().await.map_err(|_| ())?.error_for_status().map_err(|_| ())?;
        let set: JwkSet = resp.json().await.map_err(|_| ())?;
        let map: HashMap<_, _> = set
            .keys
            .into_iter()
            .filter(|k| k.kty == "RSA")
            .filter_map(|k| Some((k.kid?, DecodingKey::from_rsa_components(&k.n?, &k.e?).ok()?)))
            .collect();
        // Tập khoá rỗng coi như lỗi tải: không xoá khoá đang lưu đệm.
        if map.is_empty() { Err(()) } else { Ok(map) }
    }
}
