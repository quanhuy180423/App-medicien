//! Email OTP (AC-56..65). Server chỉ lưu băm có khoá của email chuẩn hoá và của mã (Q-24); không log email/mã/thư.
use std::sync::Arc;

use axum::Json;
use axum::body::Bytes;
use axum::extract::State;
use axum::extract::rejection::BytesRejection;
use mongodb::bson::{DateTime, Document, doc};
use serde_json::{Value, json};

use crate::error::ApiError;
use crate::mail::Mail;
use crate::{AppState, ensure_indexes, sha256_hex, start_session};

const HOUR_MS: i64 = 3600 * 1000;

/// Chuẩn hoá (cắt khoảng trắng đầu/cuối, chữ thường Unicode) rồi kiểm theo AC-57; `None` nếu sai.
fn normalize_email(raw: &str) -> Option<String> {
    let e = raw.trim().to_lowercase();
    let (local, domain) = e.split_once('@')?;
    let ok = !domain.contains('@')
        && !local.is_empty()
        && local.chars().count() <= 64
        && domain.contains('.')
        && !domain.starts_with('.')
        && !domain.ends_with('.')
        && !domain.contains("..")
        && e.chars().count() <= 254
        // Ký tự đặc biệt cho phép viết `x<nannhan@c.d>`: mỗi cách viết một bộ đếm nhưng cùng một hộp thư.
        && !e.chars().any(|c| c.is_whitespace() || c.is_control() || "<>()[]\\,;:\"".contains(c));
    ok.then_some(e)
}

// ponytail: băm trộn khoá bằng nối chuỗi (không phải HMAC chuẩn); đủ cho định danh/OTP không bị kẻ tấn công chọn hậu tố. Muốn chuẩn thì đổi sang HMAC-SHA256.
fn keyed(s: &AppState, purpose: &str, data: &str) -> String {
    sha256_hex(&format!("{purpose}\0{}\0{data}", s.cfg.email_pepper))
}

/// So sánh thời gian không đổi theo độ dài.
fn ct_eq(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

fn parse_body(body: Result<Bytes, BytesRejection>) -> Result<Value, ApiError> {
    let body = body.map_err(|r| {
        if r.status() == axum::http::StatusCode::PAYLOAD_TOO_LARGE { ApiError::PayloadTooLarge } else { ApiError::InvalidRequest("Không đọc được thân yêu cầu.") }
    })?;
    serde_json::from_slice(&body).map_err(|_| ApiError::InvalidRequest("Thân phải là JSON."))
}

fn email_of(v: &Value) -> Result<String, ApiError> {
    v.get("email").and_then(Value::as_str).and_then(normalize_email).ok_or(ApiError::InvalidRequest("Email không hợp lệ."))
}

fn now_ms() -> i64 {
    DateTime::now().timestamp_millis()
}

/// Số giây chờ làm tròn lên, tối thiểu 1.
fn secs_up(ms: i64) -> u64 {
    ((ms + 999) / 1000).max(1) as u64
}

pub async fn request(State(s): State<Arc<AppState>>, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let email = email_of(&parse_body(body)?)?;
    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;
    let eh = keyed(&s, "email", &email);

    // Tuần tự theo email để hai yêu cầu đồng thời không cùng lọt qua giới hạn.
    let _guard = s.lock(&format!("otp:{eh}")).await;

    let otps = s.db.collection::<Document>("otps");
    let now = now_ms();
    // Đọc DB trước SMTP: Mongo dừng thì db_unavailable dù bộ gửi thư cũng hỏng (AC-65).
    let state = otps.find_one(doc! {"_id": &eh}).await?;
    let prev_hash = state.as_ref().and_then(|d| d.get_str("code_hash").ok()).map(str::to_owned);
    let mut sends: Vec<i64> = state
        .and_then(|d| d.get_array("sends").ok().map(|a| a.iter().filter_map(|b| b.as_i64()).collect()))
        .unwrap_or_default();
    sends.retain(|t| *t > now - HOUR_MS);
    sends.sort_unstable();

    let resend_wait = sends.last().map_or(0, |t| t + s.cfg.otp_resend.as_millis() as i64 - now);
    let max = s.cfg.otp_max_per_hour as usize;
    // Cửa sổ trượt: lần gửi mới chỉ được khi chỉ còn < max lần trong 3600 giây.
    let hour_wait = if sends.len() >= max { sends[sends.len() - max] + HOUR_MS - now } else { 0 };
    let wait = resend_wait.max(hour_wait);
    if wait > 0 {
        return Err(ApiError::RateLimited(secs_up(wait)));
    }

    // Số 6 chữ số có thể bắt đầu bằng 0. Gửi thư xong mới thay mã cũ và mới tính lượt (AC-65).
    let code = format!("{:06}", rand::random_range(0..1_000_000u32));
    let minutes = (s.cfg.otp_ttl.as_secs().div_ceil(60)).max(1);
    s.mailer
        .send(Mail {
            to: email,
            subject: "Mã đăng nhập Medicine".into(),
            body: format!(
                "Mã đăng nhập Medicine của bạn là {code}.\nMã có hiệu lực trong {minutes} phút và chỉ dùng được một lần.\nNếu bạn không yêu cầu mã này, hãy bỏ qua thư này."
            ),
        })
        .await
        .map_err(|_| ApiError::EmailUnavailable)?;

    sends.push(now);
    let expires_at = DateTime::from_millis(now + s.cfg.otp_ttl.as_millis() as i64);
    let purge_at = DateTime::from_millis(expires_at.timestamp_millis().max(now + HOUR_MS));
    let mut update = doc! {"$set": {"code_hash": keyed(&s, "otp", &format!("{eh}\0{code}")), "expires_at": expires_at, "attempts": 0i32, "sends": sends, "purge_at": purge_at}};
    if let Some(prev) = prev_hash {
        update.insert("$push", doc! {"old": {"$each": [prev], "$slice": -(s.cfg.otp_max_per_hour as i32)}});
    }
    otps.update_one(doc! {"_id": &eh}, update).upsert(true).await?;
    Ok(Json(json!({"status": "ok"})))
}

pub async fn verify(State(s): State<Arc<AppState>>, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let v = parse_body(body)?;
    let email = email_of(&v)?;
    let code = v
        .get("code")
        .and_then(Value::as_str)
        .filter(|c| c.len() == 6 && c.bytes().all(|b| b.is_ascii_digit()))
        .ok_or(ApiError::InvalidRequest("Mã phải gồm đúng 6 chữ số."))?;
    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;
    let eh = keyed(&s, "email", &email);

    let otps = s.db.collection::<Document>("otps");
    let now = DateTime::now();
    let given = keyed(&s, "otp", &format!("{eh}\0{code}"));
    let doc = otps.find_one(doc! {"_id": &eh}).await?;
    let usable = |d: &Document| {
        d.get_datetime("expires_at").is_ok_and(|e| e.timestamp_millis() > now.timestamp_millis())
            && i64::from(d.get_i32("attempts").unwrap_or(i32::MAX)) < i64::from(s.cfg.otp_max_attempts)
    };
    // Mã không còn dùng được (chưa từng yêu cầu, hết hạn, đã dùng, bị thay, quá số lần thử): otp_expired dù gõ đúng hay sai.
    let stored = doc
        .as_ref()
        .filter(|d| usable(d))
        .and_then(|d| d.get_str("code_hash").ok())
        .map(str::to_owned)
        .ok_or(ApiError::OtpExpired)?;
    let is_old = doc.as_ref().and_then(|d| d.get_array("old").ok()).is_some_and(|a| a.iter().filter_map(|b| b.as_str()).any(|h| ct_eq(h, &given)));
    // Lọc nguyên tử trên đúng mã đang lưu: đua nhau chỉ một yêu cầu tiêu được mã, và số lần thử không bị vượt.
    let still = doc! {"_id": &eh, "code_hash": &stored, "expires_at": {"$gt": now}, "attempts": {"$lt": s.cfg.otp_max_attempts as i32}};
    if !ct_eq(&stored, &given) && is_old {
        return Err(ApiError::OtpExpired); // mã đã bị mã mới thay hoặc đã dùng
    }
    if ct_eq(&stored, &given) {
        let consume = doc! {"$unset": {"code_hash": ""}, "$push": {"old": {"$each": [&stored], "$slice": -(s.cfg.otp_max_per_hour as i32)}}};
        let r = otps.update_one(still, consume).await?;
        if r.modified_count == 0 {
            return Err(ApiError::OtpExpired);
        }
        return start_session(&s, "email", &eh).await;
    }
    let r = otps.update_one(still, doc! {"$inc": {"attempts": 1}}).await?;
    Err(if r.modified_count == 0 { ApiError::OtpExpired } else { ApiError::OtpInvalid })
}

#[cfg(test)]
mod tests {
    use super::normalize_email;

    #[test]
    fn email_rules() {
        assert_eq!(normalize_email("  A.B@Example.COM ").as_deref(), Some("a.b@example.com"));
        for bad in ["", "a", "a@", "@b.c", "a@b", "a@@b.c", "a@b@c.d", "a@.com", "a@b.", "a@b..c", "a b@c.d", "a@b .c", "a\u{0}b@c.d", "a@b.c\u{7}"] {
            assert!(normalize_email(bad).is_none(), "{bad:?}");
        }
        assert!(normalize_email(&format!("{}@b.c", "a".repeat(64))).is_some());
        assert!(normalize_email(&format!("{}@b.c", "a".repeat(65))).is_none());
        let long = format!("a@{}.com", "b".repeat(254 - 6));
        assert_eq!(long.chars().count(), 254);
        assert!(normalize_email(&long).is_some());
        assert!(normalize_email(&format!("a@{}.com", "b".repeat(254 - 5))).is_none());
    }
}
