//! Bộ gửi thư thay được: SMTP thật (dev trỏ tới Mailpit), hoặc bộ gửi giả do test đưa vào.
use std::future::Future;
use std::pin::Pin;

use lettre::message::{Mailbox, SinglePart};
use lettre::transport::smtp::authentication::Credentials;
use lettre::transport::smtp::client::Tls;
use lettre::{Address, AsyncSmtpTransport, AsyncTransport, Message, Tokio1Executor};

use crate::config::{SmtpConfig, SmtpTls};

pub struct Mail {
    pub to: String,
    pub subject: String,
    pub body: String,
}

/// Lỗi gửi thư; cố ý không mang chi tiết (SMTP có thể kèm địa chỉ email) để không lộ ra log hay phản hồi.
#[derive(Debug)]
pub struct MailError;

pub trait Mailer: Send + Sync {
    fn send<'a>(&'a self, mail: Mail) -> Pin<Box<dyn Future<Output = Result<(), MailError>> + Send + 'a>>;
}

/// Chưa cấu hình SMTP: mọi lần gửi đều lỗi (AC-65).
pub struct NoMailer;

impl Mailer for NoMailer {
    fn send<'a>(&'a self, _: Mail) -> Pin<Box<dyn Future<Output = Result<(), MailError>> + Send + 'a>> {
        Box::pin(async { Err(MailError) })
    }
}

pub struct SmtpMailer {
    transport: AsyncSmtpTransport<Tokio1Executor>,
    from: Mailbox,
}

impl SmtpMailer {
    // Kết nối được mở lười ở mỗi lần gửi nên SMTP dừng lúc khởi động hay bật lại sau đều không cần khởi động lại backend.
    pub fn new(c: &SmtpConfig) -> Result<Self, String> {
        let b = match c.tls {
            SmtpTls::None => Ok(AsyncSmtpTransport::<Tokio1Executor>::builder_dangerous(&c.host).tls(Tls::None)),
            SmtpTls::StartTls => AsyncSmtpTransport::<Tokio1Executor>::starttls_relay(&c.host),
            SmtpTls::Tls => AsyncSmtpTransport::<Tokio1Executor>::relay(&c.host),
        }
        .map_err(|_| "SMTP_HOST không hợp lệ".to_string())?
        .port(c.port)
        .timeout(Some(std::time::Duration::from_secs(10)));
        let b = match (&c.username, &c.password) {
            (Some(u), Some(p)) => b.credentials(Credentials::new(u.clone(), p.clone())),
            _ => b,
        };
        Ok(SmtpMailer { transport: b.build(), from: c.from.parse().map_err(|_| "SMTP_FROM không hợp lệ".to_string())? })
    }
}

impl Mailer for SmtpMailer {
    fn send<'a>(&'a self, mail: Mail) -> Pin<Box<dyn Future<Output = Result<(), MailError>> + Send + 'a>> {
        Box::pin(async move {
            let msg = Message::builder()
                .from(self.from.clone())
                // Địa chỉ trần, không nhận dạng "Tên <địa chỉ>".
                .to(Mailbox::new(None, mail.to.parse::<Address>().map_err(|_| MailError)?))
                .subject(mail.subject)
                .singlepart(SinglePart::plain(mail.body))
                .map_err(|_| MailError)?;
            self.transport.send(msg).await.map(|_| ()).map_err(|_| {
                tracing::warn!("gửi thư thất bại");
                MailError
            })
        })
    }
}
