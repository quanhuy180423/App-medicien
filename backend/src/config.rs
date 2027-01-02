use std::net::SocketAddr;
use std::time::Duration;

pub const APPLE_JWKS_URL: &str = "https://appleid.apple.com/auth/keys";
pub const GOOGLE_JWKS_URL: &str = "https://www.googleapis.com/oauth2/v3/certs";

#[derive(Clone, Debug)]
pub struct Config {
    pub listen: SocketAddr,
    pub mongo_uri: String,
    pub mongo_db: String,
    pub jwks_url: String,
    /// `aud` mong đợi trong identity token = bundle id của app.
    pub bundle_id: String,
    pub session_ttl: Duration,
    /// GĐ3 Email OTP (AC-56..65).
    pub otp_ttl: Duration,
    pub otp_max_attempts: u32,
    pub otp_resend: Duration,
    pub otp_max_per_hour: u32,
    /// Giới hạn theo IP: chặn một nguồn bắt máy chủ gửi thư tới hàng loạt email. Chỉ bật khi có `client_ip_header`.
    pub otp_max_per_ip_hour: u32,
    /// Header do proxy của mình đặt (vd. `X-Forwarded-For`). Chỉ đặt khi backend không mở thẳng ra Internet, nếu không ai cũng giả được IP.
    pub client_ip_header: Option<String>,
    /// Khoá trộn vào băm email và OTP (Q-24); đổi giá trị thì mọi tài khoản Email cũ không đăng nhập được nữa.
    pub email_pepper: String,
    /// Không đặt `SMTP_HOST` thì gửi mã trả 503 `email_unavailable`.
    pub smtp: Option<SmtpConfig>,
    /// GĐ3 Google (AC-66..68): `aud` mong đợi. Không đặt thì đăng nhập Google trả 503 `google_unavailable`.
    pub google_client_id: Option<String>,
    pub google_jwks_url: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum SmtpTls {
    None,
    StartTls,
    Tls,
}

#[derive(Clone, Debug)]
pub struct SmtpConfig {
    pub host: String,
    pub port: u16,
    pub username: Option<String>,
    pub password: Option<String>,
    pub tls: SmtpTls,
    pub from: String,
}

/// Số nguyên dương từ biến môi trường (hoặc mặc định); `min` = 0 cho phép giá trị 0.
fn num(get: &dyn Fn(&str) -> Option<String>, key: &str, default: u64, min: u64) -> Result<u64, String> {
    match get(key) {
        Some(v) => v.parse().ok().filter(|n| *n >= min).ok_or_else(|| format!("{key} phải là số nguyên >= {min}")),
        None => Ok(default),
    }
}

const DEV_PEPPER: &str = "dev-only-pepper-khong-bi-mat";

fn smtp_from_env(get: &dyn Fn(&str) -> Option<String>, dev: bool) -> Result<Option<SmtpConfig>, String> {
    let Some(host) = get("SMTP_HOST") else { return Ok(None) };
    let tls = match get("SMTP_TLS").as_deref() {
        None | Some("starttls") => SmtpTls::StartTls,
        Some("tls") => SmtpTls::Tls,
        // Mã OTP đi trong thư: không cho gửi không mã hoá ngoài môi trường dev.
        Some("none") if dev => SmtpTls::None,
        Some("none") => return Err("SMTP_TLS=none chỉ được đặt khi APP_ENV=dev".into()),
        Some(_) => return Err("SMTP_TLS phải là none, starttls hoặc tls".into()),
    };
    let port = num(get, "SMTP_PORT", 587, 1)?;
    Ok(Some(SmtpConfig {
        host,
        port: u16::try_from(port).map_err(|_| "SMTP_PORT không hợp lệ")?,
        username: get("SMTP_USERNAME"),
        password: get("SMTP_PASSWORD"),
        tls,
        from: get("SMTP_FROM").unwrap_or_else(|| "DoseOnce <no-reply@medicine.local>".into()),
    }))
}

impl Config {
    pub fn from_env() -> Result<Self, String> {
        Self::from_lookup(|k| std::env::var(k).ok())
    }

    /// Tách `lookup` để test không phải đụng biến môi trường thật.
    pub fn from_lookup(lookup: impl Fn(&str) -> Option<String>) -> Result<Self, String> {
        let get = |k: &str| lookup(k).filter(|v| !v.is_empty());
        let dev = get("APP_ENV").as_deref() == Some("dev");
        let jwks_url = match get("APPLE_JWKS_URL") {
            Some(_) if !dev => {
                return Err("APPLE_JWKS_URL chỉ được đặt khi APP_ENV=dev; từ chối khởi động".into());
            }
            Some(u) => u,
            None => APPLE_JWKS_URL.to_string(),
        };
        let google_jwks_url = match get("GOOGLE_JWKS_URL") {
            Some(_) if !dev => {
                return Err("GOOGLE_JWKS_URL chỉ được đặt khi APP_ENV=dev; từ chối khởi động".into());
            }
            Some(u) => u,
            None => GOOGLE_JWKS_URL.to_string(),
        };
        let ttl: u64 = match get("SESSION_TTL_SECONDS") {
            Some(v) => v.parse().ok().filter(|n| *n > 0).ok_or("SESSION_TTL_SECONDS phải là số nguyên dương")?,
            None => 30 * 24 * 3600,
        };
        let u32_of = |k: &str, d: u64, min: u64| -> Result<u32, String> {
            u32::try_from(num(&get, k, d, min)?).map_err(|_| format!("{k} quá lớn"))
        };
        let smtp = smtp_from_env(&get, dev)?;
        let email_pepper = match get("EMAIL_PEPPER") {
            Some(p) => p,
            // Có gửi thư thật mà thiếu khoá thì từ chối khởi động, tránh lưu băm email không có khoá.
            None if smtp.is_some() && !dev => return Err("EMAIL_PEPPER bắt buộc khi đặt SMTP_HOST ngoài APP_ENV=dev".into()),
            None => DEV_PEPPER.into(),
        };
        let listen = get("LISTEN_ADDR").unwrap_or_else(|| "127.0.0.1:8080".into());
        Ok(Config {
            listen: listen.parse().map_err(|_| format!("LISTEN_ADDR không hợp lệ: {listen}"))?,
            mongo_uri: get("MONGODB_URI").unwrap_or_else(|| "mongodb://127.0.0.1:27018".into()),
            mongo_db: get("MONGODB_DB").unwrap_or_else(|| "medicine".into()),
            jwks_url,
            bundle_id: get("APPLE_BUNDLE_ID").unwrap_or_else(|| "huytrinh.Medicine".into()),
            session_ttl: Duration::from_secs(ttl),
            otp_ttl: Duration::from_secs(num(&get, "OTP_TTL_SECONDS", 600, 1)?),
            otp_max_attempts: u32_of("OTP_MAX_ATTEMPTS", 5, 1)?,
            otp_resend: Duration::from_secs(num(&get, "OTP_RESEND_SECONDS", 60, 0)?),
            otp_max_per_hour: u32_of("OTP_MAX_PER_HOUR", 5, 1)?,
            otp_max_per_ip_hour: u32_of("OTP_MAX_PER_IP_HOUR", 30, 1)?,
            client_ip_header: get("CLIENT_IP_HEADER"),
            email_pepper,
            smtp,
            google_client_id: get("GOOGLE_CLIENT_ID"),
            google_jwks_url,
        })
    }
}
