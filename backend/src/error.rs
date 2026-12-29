use axum::Json;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use mongodb::error::{ErrorKind, WriteFailure};

/// Mã lỗi theo hợp đồng lỗi chung (AC); thân luôn là {"error":{"code","message"}}.
#[derive(Debug)]
pub enum ApiError {
    InvalidRequest(&'static str),
    ValidationFailed(&'static str),
    PayloadTooLarge,
    InvalidToken,
    Unauthorized,
    SessionExpired,
    NotFound,
    AppleKeysUnavailable,
    GoogleUnavailable,
    DbUnavailable,
    OtpInvalid,
    OtpExpired,
    /// Số giây chờ (làm tròn lên, >= 1) đặt vào header `Retry-After`.
    RateLimited(u64),
    EmailUnavailable,
    InviteInvalid,
    OwnInvite,
    ViewerLimit,
}

impl ApiError {
    fn parts(&self) -> (StatusCode, &'static str, &'static str) {
        use ApiError::*;
        match self {
            InvalidRequest(m) => (StatusCode::BAD_REQUEST, "invalid_request", m),
            ValidationFailed(m) => (StatusCode::BAD_REQUEST, "validation_failed", m),
            PayloadTooLarge => (StatusCode::PAYLOAD_TOO_LARGE, "payload_too_large", "Yêu cầu quá lớn."),
            InvalidToken => (StatusCode::UNAUTHORIZED, "invalid_token", "Identity token không hợp lệ."),
            Unauthorized => (StatusCode::UNAUTHORIZED, "unauthorized", "Thiếu hoặc sai token phiên."),
            SessionExpired => (StatusCode::UNAUTHORIZED, "session_expired", "Phiên đã hết hạn."),
            NotFound => (StatusCode::NOT_FOUND, "not_found", "Không tìm thấy."),
            AppleKeysUnavailable => (StatusCode::SERVICE_UNAVAILABLE, "apple_keys_unavailable", "Chưa lấy được khoá của Apple."),
            GoogleUnavailable => (StatusCode::SERVICE_UNAVAILABLE, "google_unavailable", "Chưa xác minh được với Google."),
            DbUnavailable => (StatusCode::SERVICE_UNAVAILABLE, "db_unavailable", "Cơ sở dữ liệu chưa sẵn sàng."),
            OtpInvalid => (StatusCode::UNAUTHORIZED, "otp_invalid", "Mã không đúng."),
            OtpExpired => (StatusCode::UNAUTHORIZED, "otp_expired", "Mã không còn dùng được."),
            RateLimited(_) => (StatusCode::TOO_MANY_REQUESTS, "rate_limited", "Yêu cầu quá nhiều, hãy thử lại sau."),
            EmailUnavailable => (StatusCode::SERVICE_UNAVAILABLE, "email_unavailable", "Chưa gửi được thư."),
            InviteInvalid => (StatusCode::BAD_REQUEST, "invite_invalid", "Mã mời không dùng được."),
            OwnInvite => (StatusCode::CONFLICT, "own_invite", "Đây là mã mời của chính bạn."),
            ViewerLimit => (StatusCode::CONFLICT, "viewer_limit", "Người này đã đủ số người xem."),
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let (status, code, message) = self.parts();
        let mut resp = (status, Json(serde_json::json!({"error": {"code": code, "message": message}}))).into_response();
        if let ApiError::RateLimited(secs) = self {
            resp.headers_mut().insert(axum::http::header::RETRY_AFTER, secs.into());
        }
        resp
    }
}

// ponytail: mọi lỗi Mongo đều coi là db_unavailable (không phân biệt mạng/logic); chưa tách (kể cả ở endpoint dữ liệu GĐ2).
impl From<mongodb::error::Error> for ApiError {
    fn from(e: mongodb::error::Error) -> Self {
        // Chỉ ghi loại lỗi, không ghi nội dung có thể chứa dữ liệu.
        tracing::warn!("lỗi MongoDB: {}", e.kind);
        ApiError::DbUnavailable
    }
}

pub fn is_duplicate_key(e: &mongodb::error::Error) -> bool {
    matches!(&*e.kind, ErrorKind::Write(WriteFailure::WriteError(w)) if w.code == 11000)
}
