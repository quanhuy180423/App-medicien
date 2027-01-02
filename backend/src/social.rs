//! GĐ4/GĐ5: xoá tài khoản (AC-94, 95), mã mời, liên kết người thân, dữ liệu chỉ xem (AC-109..119).
//! Mọi thao tác đổi mã mời/liên kết giữ chung khoá "links" nên kiểm rồi ghi là nguyên tử; thứ tự khoá: "links" rồi tài khoản.
// ponytail: một khoá chung trong tiến trình; đủ cho một bản backend, nhiều bản thì cần transaction/khoá phân tán.
use std::collections::HashMap;
use std::sync::Arc;

use axum::Json;
use axum::body::Bytes;
use axum::extract::rejection::BytesRejection;
use axum::extract::{Path, State};
use axum::http::HeaderMap;
use mongodb::bson::{Bson, DateTime, Document, doc, oid::ObjectId};
use mongodb::options::IndexOptions;
use mongodb::{Collection, Database, IndexModel};
use serde_json::{Map, Value, json};

use crate::error::ApiError;
use crate::sync::{account_of, device_rank};
use crate::{AppState, account_of_id, authenticate, ensure_indexes as ensure_all, require_account, rfc3339, sha256_hex};

const INVITE_TTL_MS: i64 = 15 * 60 * 1000;
const FAIL_WINDOW_MS: i64 = 15 * 60 * 1000;
const MAX_FAILS: usize = 5;
const MAX_VIEWERS: u64 = 5;
const MAX_NAME_CHARS: usize = 30;
const DAY_MS: i64 = 86_400_000;
/// Giây từ 1970 tới 2001: app mã hoá ngày giờ trong `data` theo mốc 2001.
const APPLE_EPOCH: i64 = 978_307_200;
const LINKS: &str = "links";

pub(crate) async fn ensure_indexes(db: &Database, unique: IndexOptions, ttl: IndexOptions) -> Result<(), mongodb::error::Error> {
    let idx = |keys: Document, opts: Option<IndexOptions>| IndexModel::builder().keys(keys).options(opts).build();
    let links = db.collection::<Document>(LINKS);
    links.create_index(idx(doc! {"owner_id": 1, "viewer_id": 1}, Some(unique.clone()))).await?;
    links.create_index(idx(doc! {"viewer_id": 1}, None)).await?;
    let invites = db.collection::<Document>("invites");
    invites.create_index(idx(doc! {"code_hash": 1}, Some(unique))).await?;
    invites.create_index(idx(doc! {"purge_at": 1}, Some(ttl.clone()))).await?;
    db.collection::<Document>("invite_fails").create_index(idx(doc! {"purge_at": 1}, Some(ttl))).await?;
    db.collection::<Document>("sessions").create_index(idx(doc! {"account_id": 1}, None)).await?;
    Ok(())
}

fn coll(db: &Database, name: &str) -> Collection<Document> {
    db.collection(name)
}

async fn caller(s: &AppState, headers: &HeaderMap) -> Result<(String, Document), ApiError> {
    let (_, session) = authenticate(s, headers).await?;
    let acct = account_of(&session)?;
    s.indexes.get_or_try_init(|| ensure_all(&s.db)).await?;
    Ok((acct, session))
}

async fn find_all(c: &Collection<Document>, filter: Document) -> Result<Vec<Document>, ApiError> {
    let mut cur = c.find(filter).await?;
    let mut out = Vec::new();
    while cur.advance().await? {
        out.push(cur.deserialize_current()?);
    }
    Ok(out)
}

/// Xoá theo thứ tự để lỗi giữa chừng vẫn gọi lại được bằng cùng token: phiên đang dùng xoá cuối cùng.
/// Bộ đếm giới hạn (`invite_fails`, số lần gửi trong `otps`) KHÔNG xoá, để xoá rồi đăng nhập lại không lách được; TTL tự dọn.
pub async fn delete_account(State(s): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<Value>, ApiError> {
    let (hash, session) = authenticate(&s, &headers).await?;
    let acct = account_of(&session)?;
    // Chạy riêng: app ngắt kết nối giữa chừng không được cắt ngang việc xoá.
    tokio::spawn(wipe_account(s, acct, hash)).await.map_err(|_| ApiError::DbUnavailable)??;
    Ok(Json(json!({"status": "ok"})))
}

async fn wipe_account(s: Arc<AppState>, acct: String, hash: String) -> Result<(), ApiError> {
    s.indexes.get_or_try_init(|| ensure_all(&s.db)).await?;
    let _links = s.lock(LINKS).await;
    // Lần đẩy đang chạy xong trước; lần đến sau thấy tài khoản không còn và không ghi gì.
    let _account = s.lock(&acct).await;
    let db = &s.db;
    coll(db, LINKS).delete_many(doc! {"$or": [{"owner_id": &acct}, {"viewer_id": &acct}]}).await?;
    for name in ["invites", "sync_state"] {
        coll(db, name).delete_one(doc! {"_id": &acct}).await?;
    }
    // Email: huỷ mã OTP còn hiệu lực (tra theo định danh = băm email); đọc trước khi xoá tài khoản.
    if let Some(a) = account_of_id(db, &acct).await? {
        if a.get_str("provider") == Ok("email") {
            coll(db, "otps").update_one(doc! {"_id": a.get_str("ident").unwrap_or_default()}, doc! {"$unset": {"code_hash": "", "old": ""}}).await?;
        }
    }
    // Tài khoản trước bản ghi: lỗi sau bước này thì app nhận 401 khi đẩy, đăng nhập lại ra tài khoản mới và đẩy lại toàn bộ.
    // Ngược lại thì còn tài khoản sống với kho rỗng, máy mới đăng nhập vào sẽ thiếu lịch sử uống.
    if let Ok(oid) = ObjectId::parse_str(&acct) {
        coll(db, "accounts").delete_one(doc! {"_id": oid}).await?;
    }
    wipe_records(db, &acct).await?;
    coll(db, "sessions").delete_many(doc! {"account_id": &acct, "_id": {"$ne": &hash}}).await?;
    coll(db, "sessions").delete_one(doc! {"_id": &hash}).await?;
    Ok(())
}

async fn wipe_records(db: &Database, acct: &str) -> Result<(), ApiError> {
    coll(db, "records").delete_many(doc! {"account_id": acct}).await?;
    coll(db, "counters").delete_one(doc! {"_id": acct}).await?;
    Ok(())
}

/// Dọn bản ghi còn sót khi lần xoá tài khoản bị lỗi giữa chừng mà không được gọi lại. Chạy lúc khởi động.
// ponytail: `distinct` trả tối đa 16 MB (vài trăm nghìn tài khoản); nhiều hơn thì đổi sang aggregation.
pub async fn purge_orphans(s: &AppState) -> Result<(), ApiError> {
    for id in coll(&s.db, "records").distinct("account_id", doc! {}).await? {
        let Some(acct) = id.as_str() else { continue };
        let _guard = s.lock(acct).await;
        // Id tài khoản không bao giờ dùng lại nên đã không còn thì xoá là an toàn.
        if account_of_id(&s.db, acct).await?.is_none() {
            wipe_records(&s.db, acct).await?;
        }
    }
    Ok(())
}

fn code_hash(s: &AppState, code: &str) -> String {
    sha256_hex(&format!("invite\0{}\0{code}", s.cfg.email_pepper))
}

pub async fn create_invite(State(s): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<Value>, ApiError> {
    let (acct, _) = caller(&s, &headers).await?;
    let _links = s.lock(LINKS).await;
    require_account(&s.db, &acct).await?;
    let invites = coll(&s.db, "invites");
    let (code, hash) = loop {
        let code = format!("{:08}", rand::random_range(0..100_000_000u32));
        let hash = code_hash(&s, &code);
        if invites.find_one(doc! {"code_hash": &hash}).await?.is_none() {
            break (code, hash);
        }
    };
    let expires_at = DateTime::from_millis(DateTime::now().timestamp_millis() + INVITE_TTL_MS);
    // `_id` = chủ mã nên mã mới thay mã cũ.
    invites
        .update_one(doc! {"_id": &acct}, doc! {"$set": {"code_hash": hash, "expires_at": expires_at, "purge_at": expires_at}})
        .upsert(true)
        .await?;
    Ok(Json(json!({"code": code, "expires_at": rfc3339(expires_at)})))
}

fn link_of_viewer(d: &Document) -> Value {
    json!({"id": d.get_object_id("_id").map(ObjectId::to_hex).unwrap_or_default(),
           "name": d.get_str("name").unwrap_or_default(),
           "linked_at": d.get_datetime("linked_at").ok().map(|t| rfc3339(*t))})
}

pub async fn redeem_invite(State(s): State<Arc<AppState>>, headers: HeaderMap, body: Result<Bytes, BytesRejection>) -> Result<Json<Value>, ApiError> {
    let (acct, _) = caller(&s, &headers).await?;
    let bad = || ApiError::InvalidRequest("Thân phải là JSON có code và name (tên gọi 1 đến 30 ký tự).");
    let v: Value = serde_json::from_slice(&body.map_err(|_| bad())?).map_err(|_| bad())?;
    let code = v["code"].as_str().ok_or_else(bad)?;
    let name = v["name"].as_str().map(str::trim).filter(|n| (1..=MAX_NAME_CHARS).contains(&n.chars().count())).ok_or_else(bad)?;

    let _links = s.lock(LINKS).await;
    let account = require_account(&s.db, &acct).await?;
    let provider = account.get_str("provider").unwrap_or_default();
    let ident = account.get_str("ident").unwrap_or_default();
    let now = DateTime::now().timestamp_millis();

    // Đếm theo danh tính đăng nhập (băm), không theo account id: xoá tài khoản rồi đăng nhập lại vẫn bị chặn.
    let who = sha256_hex(&format!("{provider}\0{ident}"));
    let fails = coll(&s.db, "invite_fails");
    let recent: Vec<i64> = fails
        .find_one(doc! {"_id": &who})
        .await?
        .and_then(|d| d.get_array("at").ok().map(|a| a.iter().filter_map(Bson::as_i64).filter(|t| *t > now - FAIL_WINDOW_MS).collect()))
        .unwrap_or_default();
    if recent.len() >= MAX_FAILS {
        let wait = recent[recent.len() - MAX_FAILS] + FAIL_WINDOW_MS - now;
        return Err(ApiError::RateLimited(((wait + 999) / 1000).max(1) as u64));
    }

    let invites = coll(&s.db, "invites");
    let hash = code_hash(&s, code);
    let live = doc! {"code_hash": &hash, "expires_at": {"$gt": DateTime::from_millis(now)}};
    let Some(invite) = invites.find_one(live.clone()).await? else {
        let mut at = recent;
        at.push(now);
        fails
            .update_one(doc! {"_id": &who}, doc! {"$set": {"at": at, "purge_at": DateTime::from_millis(now + FAIL_WINDOW_MS)}})
            .upsert(true)
            .await?;
        return Err(ApiError::InviteInvalid);
    };
    let owner = invite.get_str("_id").map_err(|_| ApiError::InviteInvalid)?.to_owned();
    if owner == acct {
        return Err(ApiError::OwnInvite);
    }
    let links = coll(&s.db, LINKS);
    let pair = doc! {"owner_id": &owner, "viewer_id": &acct};
    if links.find_one(pair.clone()).await?.is_none() && links.count_documents(doc! {"owner_id": &owner}).await? >= MAX_VIEWERS {
        return Err(ApiError::ViewerLimit); // mã còn nguyên: chủ gỡ một người là dùng được
    }
    // Tiêu mã trước khi tạo liên kết: lỗi giữa chừng thì mất mã chứ không dùng được hai lần.
    if invites.delete_one(live).await?.deleted_count == 0 {
        return Err(ApiError::InviteInvalid);
    }
    // Apple/Google: server tự che từ `sub`. Email: server chỉ lưu băm (Q-24) nên không có nhãn.
    let label = (provider != "email").then(|| {
        let tail: Vec<char> = ident.chars().rev().take(4).collect();
        format!("····{}", tail.into_iter().rev().collect::<String>())
    });
    let link = links
        .find_one_and_update(
            pair,
            doc! {"$set": {"name": name}, "$setOnInsert": {"provider": provider, "label": label, "linked_at": DateTime::from_millis(now)}},
        )
        .upsert(true)
        .return_document(mongodb::options::ReturnDocument::After)
        .await?
        .ok_or(ApiError::DbUnavailable)?;
    Ok(Json(link_of_viewer(&link)))
}

pub async fn list_links(State(s): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<Value>, ApiError> {
    let (acct, _) = caller(&s, &headers).await?;
    let links = coll(&s.db, LINKS);
    let mut mine = find_all(&links, doc! {"owner_id": &acct}).await?;
    let mut theirs = find_all(&links, doc! {"viewer_id": &acct}).await?;
    for l in [&mut mine, &mut theirs] {
        l.sort_by_key(|d| d.get_datetime("linked_at").map(|t| t.timestamp_millis()).unwrap_or(0));
    }
    // Chủ dữ liệu không thấy tên gọi người xem đặt; người xem không thấy gì về tài khoản của chủ.
    let viewers: Vec<Value> = mine
        .iter()
        .map(|d| {
            json!({"id": d.get_object_id("_id").map(ObjectId::to_hex).unwrap_or_default(),
                   "provider": d.get_str("provider").unwrap_or_default(),
                   "account_label": d.get_str("label").ok(),
                   "linked_at": d.get_datetime("linked_at").ok().map(|t| rfc3339(*t))})
        })
        .collect();
    let watching: Vec<Value> = theirs.iter().map(link_of_viewer).collect();
    Ok(Json(json!({"viewers": viewers, "watching": watching})))
}

pub async fn unlink(State(s): State<Arc<AppState>>, headers: HeaderMap, Path(id): Path<String>) -> Result<Json<Value>, ApiError> {
    let (acct, _) = caller(&s, &headers).await?;
    let id = ObjectId::parse_str(&id).map_err(|_| ApiError::NotFound)?;
    let _links = s.lock(LINKS).await;
    let r = coll(&s.db, LINKS).delete_one(doc! {"_id": id, "$or": [{"owner_id": &acct}, {"viewer_id": &acct}]}).await?;
    if r.deleted_count == 0 {
        return Err(ApiError::NotFound);
    }
    Ok(Json(json!({"status": "ok"})))
}

/// Chỉ giữ các trường được phép từ `data` của một bản ghi.
fn pick(record: &Document, fields: &[&str]) -> Map<String, Value> {
    let data = record.get_document("data").ok().and_then(|d| serde_json::to_value(d).ok()).unwrap_or_default();
    fields.iter().filter_map(|f| data.get(f).map(|v| (f.to_string(), v.clone()))).collect()
}

pub async fn view(State(s): State<Arc<AppState>>, headers: HeaderMap, Path(id): Path<String>) -> Result<Json<Value>, ApiError> {
    let (acct, _) = caller(&s, &headers).await?;
    let id = ObjectId::parse_str(&id).map_err(|_| ApiError::NotFound)?;
    let filter = doc! {"_id": id, "viewer_id": &acct};
    let links = coll(&s.db, LINKS);
    let link = links.find_one(filter.clone()).await?.ok_or(ApiError::NotFound)?;
    let owner = link.get_str("owner_id").map_err(|_| ApiError::NotFound)?;
    // Giữ khoá của chủ để không đọc nửa lô đang đẩy; kiểm liên kết lại sau khi chờ.
    let _guard = s.lock(owner).await;
    links.find_one(filter).await?.ok_or(ApiError::NotFound)?;

    let now = DateTime::now().timestamp_millis();
    // Dư một ngày so với "hôm nay và 6 ngày trước" để đủ cho mọi múi giờ mà server không cần bảng múi giờ.
    let window_start = rfc3339(DateTime::from_millis(now - 7 * DAY_MS)).chars().take(10).collect::<String>();
    let ended_before = (now - 8 * DAY_MS) / 1000 - APPLE_EPOCH;
    let records = coll(&s.db, "records");
    let of = |kind: &str| doc! {"account_id": owner, "kind": kind, "deleted": {"$ne": true}};

    // Mỗi đợt: (`endDate`, `plannedDoses`, nhóm thuốc).
    let courses: HashMap<String, (Option<f64>, Option<i64>, Option<String>)> = find_all(&records, of("course"))
        .await?
        .iter()
        .map(|c| {
            let data = pick(c, &["endDate", "plannedDoses", "prescriptionID"]);
            let end = data.get("endDate").and_then(Value::as_f64);
            (c.get_str("id").unwrap_or_default().to_owned(), (end, data.get("plannedDoses").and_then(Value::as_i64), data.get("prescriptionID").and_then(Value::as_str).map(str::to_owned)))
        })
        .collect();
    // Nhiều người dùng chung máy: chỉ lấy tên người uống của nhóm thuốc, không lấy tên nhóm (hay là tên bệnh).
    let people: HashMap<String, String> = find_all(&records, of("prescription"))
        .await?
        .iter()
        .filter_map(|p| {
            let who = pick(p, &["person"]).get("person")?.as_str().filter(|w| !w.is_empty())?.to_owned();
            Some((p.get_str("id").ok()?.to_owned(), who))
        })
        .collect();
    let mut meds: Vec<Map<String, Value>> = find_all(&records, of("medication"))
        .await?
        .iter()
        .filter_map(|r| {
            let mut m = pick(r, &["courseID", "name", "slotDoses", "pastDoses", "totalPills", "startDate", "prescriptionID"]);
            let group = m.remove("prescriptionID");
            // Thuốc không có đợt thì app coi là đã ngưng; đợt kết thúc trước cửa sổ thì không còn gì để hiện.
            let (end, planned, course_group) = courses.get(m.get("courseID")?.as_str()?)?.clone();
            if end.is_some_and(|e| e < ended_before as f64) {
                return None;
            }
            if let Some(e) = end {
                m.insert("endDate".into(), json!(e));
            }
            if let Some(p) = planned {
                m.insert("plannedDoses".into(), json!(p));
            }
            // Cùng thứ tự với app (`Medication.person`): nhóm ghi ở thuốc trước, rồi tới nhóm của đợt.
            if let Some(who) = group.as_ref().and_then(Value::as_str).or(course_group.as_deref()).and_then(|g| people.get(g)) {
                m.insert("person".into(), json!(who));
            }
            m.insert("id".into(), json!(r.get_str("id").unwrap_or_default()));
            Some(m)
        })
        .collect();

    // ponytail: duyệt toàn bộ lịch sử uống để cộng viên đã uống trước cửa sổ; chậm thì chuyển sang aggregation.
    let mut taken_before: HashMap<String, i64> = HashMap::new();
    let mut intakes = Vec::new();
    for r in find_all(&records, of("intake_record")).await? {
        let i = pick(&r, &["medID", "dayID", "slotRaw", "takenAt", "pills"]);
        let (Some(med), Some(day)) = (i.get("medID").and_then(Value::as_str), i.get("dayID").and_then(Value::as_str)) else { continue };
        if !meds.iter().any(|m| m["id"] == med) {
            continue;
        }
        if day < window_start.as_str() {
            *taken_before.entry(med.to_owned()).or_default() += i.get("pills").and_then(Value::as_i64).unwrap_or(0);
        } else {
            intakes.push(i);
        }
    }
    for m in &mut meds {
        let before = m["id"].as_str().and_then(|id| taken_before.get(id)).copied().unwrap_or(0);
        m.insert("pillsTakenBefore".into(), json!(before));
    }

    let in_window = |i: &Map<String, Value>| i.get("dayID").and_then(Value::as_str).is_some_and(|d| d >= window_start.as_str());
    let snoozes: Vec<_> = find_all(&records, of("dose_snooze")).await?.iter().map(|r| pick(r, &["dayID", "slotRaw", "until"])).filter(in_window).collect();
    let skips: Vec<_> = find_all(&records, of("skip_record")).await?.iter().map(|r| pick(r, &["dayID", "slotRaw"])).filter(in_window).collect();
    let slot_times = records.find_one(of("slot_times")).await?.map(|r| pick(&r, &["sang", "trua", "toi"]));
    let state = coll(&s.db, "sync_state").find_one(doc! {"_id": owner}).await?;

    // Máy phụ đồng bộ không được làm "đã đồng bộ" mới hơn máy đang ghi liều.
    let primary = state.as_ref().and_then(|d| d.get_array("devices").ok()).and_then(|a| a.iter().filter_map(Bson::as_document).max_by_key(|d| device_rank(d)));

    Ok(Json(json!({
        "time_zone": primary.and_then(|d| d.get_str("time_zone").ok()),
        "synced_at": primary.and_then(|d| d.get_datetime("synced_at").ok()).map(|t| rfc3339(*t)),
        "server_time": rfc3339(DateTime::from_millis(now)),
        "window_start": window_start,
        "slot_times": slot_times,
        "meds": meds,
        "intakes": intakes,
        "snoozes": snoozes,
        "skips": skips,
    })))
}
