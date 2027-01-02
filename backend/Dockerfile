FROM rust:1-slim-trixie AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY src src
RUN --mount=type=cache,target=/usr/local/cargo/registry --mount=type=cache,target=/app/target \
    cargo build --release --locked && cp target/release/medicine-backend /medicine-backend

# Không có shell, chạy bằng người dùng thường, có sẵn chứng chỉ CA để gọi Apple/Google/SMTP.
FROM gcr.io/distroless/cc-debian13:nonroot
COPY --from=build /medicine-backend /medicine-backend
CMD ["/medicine-backend"]
