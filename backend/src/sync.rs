//! Đồng bộ GĐ2: đẩy theo lô, kéo tăng dần bằng con trỏ, lấy theo id. Hợp đồng đầy đủ ở backend/README.md.
//! Quy tắc xung đột nằm trọn trong `apply`; server không hiểu quan hệ cha-con nên không tự suy ra bia mộ.
use std::sync::Arc;

use axum::Json;
use axum::body::Bytes;
use axum::extract::rejection::{BytesRejection, QueryRejection};
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode};
use mongodb::Collection;
use mongodb::bson::{DateTime, Document, doc};
use serde::Deserialize;
use serde_json::{Map, Value, json};

use crate::error::{ApiError, is_duplicate_key};
use crate::{AppState, authenticate, ensure_indexes, require_account, rfc3339};

pub const MAX_PUSH_BYTES: usize = 10 * 1024 * 1024;
/// Một trang kéo dừng khi đủ chừng này byte (ảnh thuốc có thể vài MB) hoặc đủ `limit` bản ghi.
const PAGE_BYTES: usize = 4 * 1024 * 1024;
const DEFAULT_LIMIT: u32 = 200;
const MAX_LIMIT: u32 = 500;
const KINDS: [&str; 8] = ["prescription", "course", "medication", "intake_record", "dose_snooze", "skip_record", "slot_times", "care_record"];
const SINGLETON_ID: &str = "slot_times";

struct Change {
    kind: &'static str,
    id: String,
    /// None = bia mộ.
    data: Option<Document>,
}

fn bad(m: &'static str) -> ApiError {
    ApiError::ValidationFailed(m)
}

fn valid_day(s: &str) -> bool {
    let b = s.as_bytes();
    if b.len() != 10 || b[4] != b'-' || b[7] != b'-' {
        return false;
    }
    let num = |r: std::ops::Range<usize>| s.get(r).filter(|t| t.bytes().all(|c| c.is_ascii_digit())).and_then(|t| t.parse::<u32>().ok());
    matches!((num(0..4), num(5..7), num(8..10)), (Some(_), Some(1..=12), Some(1..=31)))
}

fn nonneg(v: &Value) -> bool {
    v.as_i64().is_some_and(|n| n >= 0)
}

fn parse(v: &Value) -> Result<Change, ApiError> {
    let o = v.as_object().ok_or(bad("Bản ghi phải là đối tượng JSON."))?;
    let kind = o.get("kind").and_then(Value::as_str).and_then(|k| KINDS.iter().find(|x| **x == k)).ok_or(bad("kind không hợp lệ."))?;
    let id = o.get("id").and_then(Value::as_str).filter(|i| !i.is_empty() && i.len() <= 128).ok_or(bad("Thiếu id hoặc id không hợp lệ."))?;
    if *kind == "slot_times" && id != SINGLETON_ID {
        return Err(bad("Cài đặt giờ cữ phải có id \"slot_times\"."));
    }
    let deleted = match o.get("deleted") {
        None | Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        _ => return Err(bad("deleted phải là true/false.")),
    };
    let data = if deleted {
        None // bia mộ chỉ cần kind + id
    } else {
        let d = o.get("data").and_then(Value::as_object).ok_or(bad("Thiếu data."))?;
        check_data(kind, d)?;
        Some(mongodb::bson::to_document(d).map_err(|_| bad("data có số hoặc kiểu không lưu được."))?)
    };
    Ok(Change { kind, id: id.to_owned(), data })
}

fn check_data(kind: &str, d: &Map<String, Value>) -> Result<(), ApiError> {
    let day_slot = || -> Result<(), ApiError> {
        d.get("dayID").and_then(Value::as_str).filter(|s| valid_day(s)).ok_or(bad("dayID sai định dạng YYYY-MM-DD."))?;
        d.get("slotRaw").and_then(Value::as_str).filter(|s| matches!(*s, "sang" | "trua" | "toi")).ok_or(bad("slotRaw phải là sang, trua hoặc toi."))?;
        Ok(())
    };
    match kind {
        "intake_record" => {
            d.get("medID").and_then(Value::as_str).filter(|s| !s.is_empty()).ok_or(bad("Thiếu medID."))?;
            day_slot()?;
            d.get("pills").filter(|p| nonneg(p)).ok_or(bad("pills phải là số nguyên không âm."))?;
        }
        "dose_snooze" | "skip_record" => day_slot()?,
        "medication" => {
            if d.get("totalPills").is_some_and(|p| !nonneg(p)) {
                return Err(bad("totalPills phải là số nguyên không âm."));
            }
            if let Some(sd) = d.get("slotDoses") {
                if !sd.as_object().is_some_and(|m| m.values().all(nonneg)) {
                    return Err(bad("slotDoses phải là đối tượng số nguyên không âm."));
                }
            }
            if d.get("photo").is_some_and(|p| !p.is_string() && !p.is_null()) {
                return Err(bad("photo phải là chuỗi base64 hoặc null."));
            }
        }
        "care_record" => {
            for f in ["typeRaw", "payload"] {
                d.get(f).and_then(Value::as_str).filter(|s| !s.is_empty()).ok_or(bad("Thiếu typeRaw hoặc payload."))?;
            }
        }
        _ => {}
    }
    Ok(())
}

fn body_err(r: BytesRejection) -> ApiError {
    if r.status() == StatusCode::PAYLOAD_TOO_LARGE { ApiError::PayloadTooLarge } else { ApiError::InvalidRequest("Không đọc được thân yêu cầu.") }
}

fn item(d: &Document) -> Value {
    let mut o = json!({"kind": d.get_str("kind").unwrap_or_default(), "id": d.get_str("id").unwrap_or_default(), "deleted": d.get_bool("deleted").unwrap_or(false)});
    if let Ok(data) = d.get_document("data") {
        o["data"] = serde_json::to_value(data).unwrap_or(Value::Null);
    }
    o
}

/// Áp một thay đổi lên server (đã giữ khoá tài khoản). Trả `Ok` cả khi bị bỏ qua theo quy tắc.
async fn apply(c: &Collection<Document>, acct: &str, ch: &Change, seq: i64) -> Result<(), mongodb::error::Error> {
    let key = doc! {"account_id": acct, "kind": ch.kind, "id": &ch.id};
    // Bản chưa bị xoá: bia mộ đã có thì bộ lọc này không khớp, upsert đụng khoá duy nhất và ta bỏ qua (không hồi sinh).
    let mut alive = key.clone();
    alive.insert("deleted", doc! {"$ne": true});
    let r = match (&ch.data, ch.kind) {
        (None, _) => c.update_one(alive, doc! {"$set": {"deleted": true, "seq": seq}, "$unset": {"data": ""}}).upsert(true).await,
        // IntakeRecord chỉ thêm: đã có (sống hay bia mộ) thì giữ nguyên, không bao giờ sửa.
        (Some(data), "intake_record") => c.update_one(key, doc! {"$setOnInsert": {"deleted": false, "data": data, "seq": seq}}).upsert(true).await,
        (Some(data), _) => {
            // Cùng nội dung thì không đổi con trỏ, để đẩy lại lô cũ không bắt máy khác tải lại (kể cả ảnh).
            let mut same = alive.clone();
            same.insert("data", doc! {"$eq": data}); // `$eq`: nội dung của client không bao giờ được hiểu là toán tử
            if c.find_one(same).await?.is_some() {
                return Ok(());
            }
            c.update_one(alive, doc! {"$set": {"deleted": false, "data": data, "seq": seq}}).upsert(true).await
        }
    };
    match r {
        Err(e) if is_duplicate_key(&e) => Ok(()),
        r => r.map(|_| ()),
    }
}

pub(crate) fn account_of(session: &Document) -> Result<String, ApiError> {
    session.get_str("account_id").map(str::to_owned).map_err(|_| ApiError::Unauthorized)
}

pub async fn push(State(s): State<Arc<AppState>>, headers: HeaderMap, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let (_, session) = authenticate(&s, &headers).await?;
    let acct = account_of(&session)?;
    let body = body.map_err(body_err)?;
    #[derive(Deserialize)]
    struct Req {
        changes: Vec<Value>,
    }
    let req: Req = serde_json::from_slice(&body).map_err(|_| ApiError::InvalidRequest("Thân phải là JSON {\"changes\":[...]}."))?;
    // Kiểm cả lô trước khi ghi: một bản ghi sai thì không lưu gì.
    let changes = req.changes.iter().map(parse).collect::<Result<Vec<_>, _>>()?;
    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;
    if changes.is_empty() {
        return Ok(Json(json!({"accepted": 0})));
    }

    let _guard = s.lock(&acct).await;
    require_account(&s.db, &acct).await?; // tài khoản bị xoá trong lúc chờ khoá
    let top = s
        .db
        .collection::<Document>("counters")
        .find_one_and_update(doc! {"_id": &acct}, doc! {"$inc": {"seq": changes.len() as i64}})
        .upsert(true)
        .return_document(mongodb::options::ReturnDocument::After)
        .await?
        .and_then(|d| d.get_i64("seq").ok())
        .ok_or(ApiError::DbUnavailable)?;
    let records = s.db.collection::<Document>("records");
    // Ghi tuần tự theo thứ tự con trỏ: người kéo song song chỉ thấy một đoạn đầu của lô, không bao giờ thấy lỗ hổng.
    for (i, ch) in changes.iter().enumerate() {
        apply(&records, &acct, ch, top - changes.len() as i64 + 1 + i as i64).await?;
    }
    Ok(Json(json!({"accepted": changes.len()})))
}

/// Số máy giữ checkpoint mỗi tài khoản.
const MAX_DEVICES: usize = 10;

/// Máy "chính" xếp sau cùng theo thứ tự này: ghi liều gần nhất, rồi mới tới checkpoint gần nhất (mọi máy chưa ghi liều nào).
pub(crate) fn device_rank(d: &Document) -> (Option<i64>, i64) {
    let ms = |k: &str| d.get_datetime(k).ok().map(|t| t.timestamp_millis());
    (ms("last_dose_at"), ms("checked_at").unwrap_or(0))
}

/// Mỗi máy của chủ dữ liệu báo múi giờ, số thay đổi còn chờ và lần ghi liều gần nhất của chính nó.
/// Chỉ khi không còn gì chờ mới ghi `synced_at` (giờ server) cho máy đó.
pub async fn checkpoint(State(s): State<Arc<AppState>>, headers: HeaderMap, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let (_, session) = authenticate(&s, &headers).await?;
    let acct = account_of(&session)?;
    let body = body.map_err(body_err)?;
    #[derive(Deserialize)]
    struct Req {
        device_id: String,
        time_zone: String,
        pending_changes: u64,
        last_dose_at: Option<String>,
    }
    let bad = || ApiError::InvalidRequest("Thân phải là JSON có device_id, time_zone, pending_changes và last_dose_at (RFC 3339 hoặc null).");
    let req: Req = serde_json::from_slice(&body).map_err(|_| bad())?;
    if req.device_id.is_empty() || req.device_id.len() > 64 {
        return Err(ApiError::InvalidRequest("device_id phải dài 1 đến 64 byte."));
    }
    // ponytail: chỉ kiểm ký tự (server không có bảng múi giờ IANA); app người xem phải tự lo tên lạ.
    let tz = &req.time_zone;
    if tz.is_empty() || tz.len() > 64 || !tz.bytes().all(|b| b.is_ascii_alphanumeric() || b"_+-/".contains(&b)) {
        return Err(ApiError::InvalidRequest("time_zone không hợp lệ."));
    }
    let now = DateTime::now();
    // Đồng hồ máy chạy nhanh không được làm máy đó thắng mãi: kẹp về giờ server.
    let dose = req.last_dose_at.as_deref().map(|t| DateTime::parse_rfc3339_str(t).map(|d| d.min(now)).map_err(|_| bad())).transpose()?;
    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;
    let _guard = s.lock(&acct).await;
    require_account(&s.db, &acct).await?;

    let states = s.db.collection::<Document>("sync_state");
    let mut devices: Vec<Document> = states
        .find_one(doc! {"_id": &acct})
        .await?
        .and_then(|d| d.get_array("devices").ok().map(|a| a.iter().filter_map(|b| b.as_document().cloned()).collect()))
        .unwrap_or_default();
    let mut mine = match devices.iter().position(|d| d.get_str("id") == Ok(&req.device_id)) {
        Some(i) => devices.swap_remove(i),
        None => doc! {"id": &req.device_id},
    };
    mine.insert("time_zone", tz);
    mine.insert("checked_at", now);
    // Chỉ tiến, không lùi: hoàn tác hay gửi null không làm máy chính mất vai trò.
    if let Some(d) = dose.max(mine.get_datetime("last_dose_at").ok().copied()) {
        mine.insert("last_dose_at", d);
    }
    if req.pending_changes == 0 {
        mine.insert("synced_at", now);
    }
    let synced_at = mine.get_datetime("synced_at").ok().map(|t| rfc3339(*t));
    devices.push(mine);
    // Đầy chỗ thì bỏ máy ít khả năng là máy chính nhất.
    devices.sort_by_key(|d| std::cmp::Reverse(device_rank(d)));
    devices.truncate(MAX_DEVICES);
    states.update_one(doc! {"_id": &acct}, doc! {"$set": {"devices": devices}}).upsert(true).await?;
    Ok(Json(json!({"synced_at": synced_at})))
}

#[derive(Deserialize)]
pub struct PullQuery {
    cursor: Option<String>,
    limit: Option<u32>,
}

pub async fn pull(State(s): State<Arc<AppState>>, headers: HeaderMap, q: Result<Query<PullQuery>, QueryRejection>) -> Result<Json<Value>, ApiError> {
    let (_, session) = authenticate(&s, &headers).await?;
    let acct = account_of(&session)?;
    let Query(q) = q.map_err(|_| ApiError::InvalidRequest("Tham số cursor/limit không hợp lệ."))?;
    let after: i64 = match q.cursor.as_deref() {
        None | Some("") => 0,
        Some(c) => c.parse().ok().filter(|n| *n >= 0).ok_or(ApiError::InvalidRequest("cursor không hợp lệ."))?,
    };
    let limit = q.limit.unwrap_or(DEFAULT_LIMIT).clamp(1, MAX_LIMIT) as usize;
    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;

    let mut cur = s.db.collection::<Document>("records").find(doc! {"account_id": &acct, "seq": {"$gt": after}}).sort(doc! {"seq": 1}).limit(limit as i64 + 1).await?;
    let (mut changes, mut bytes, mut last, mut has_more) = (Vec::new(), 0, after, false);
    while cur.advance().await? {
        if changes.len() >= limit || (bytes >= PAGE_BYTES && !changes.is_empty()) {
            has_more = true;
            break;
        }
        let d = cur.deserialize_current()?;
        let it = item(&d);
        bytes += it.to_string().len();
        last = d.get_i64("seq").unwrap_or(last);
        changes.push(it);
    }
    Ok(Json(json!({"changes": changes, "cursor": last.to_string(), "has_more": has_more})))
}

pub async fn get_record(State(s): State<Arc<AppState>>, headers: HeaderMap, Path((kind, id)): Path<(String, String)>) -> Result<Json<Value>, ApiError> {
    let (_, session) = authenticate(&s, &headers).await?;
    let acct = account_of(&session)?;
    s.indexes.get_or_try_init(|| ensure_indexes(&s.db)).await?;
    // Id của tài khoản khác, id lạ và kind lạ đều cho cùng một 404 để không lộ sự tồn tại.
    let d = s.db.collection::<Document>("records").find_one(doc! {"account_id": &acct, "kind": kind, "id": id}).await?.ok_or(ApiError::NotFound)?;
    Ok(Json(item(&d)))
}
