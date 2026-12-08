# auth-run
--- lát 1: MVP
## nền móng
- [x] bảng users + migration #users @A · xong khi: migrate chạy, có bảng users
## Đăng ký
- [x] form đăng ký @A · xong khi: submit tạo được user
- [x] API /register @A · xong khi: trả 201, email trùng trả 409
## Đăng nhập
- [x] form login @B · xong khi: hiện lỗi sai mật khẩu
- [x] API /login @B <users · xong khi: đúng mật khẩu trả 200
- [!] ký JWT #jwt @B <users · xong khi: login trả token hợp lệ
  ! B chọn JWT thay vì session, vì không cần lưu state ở server
## Dùng app
- [x] middleware chặn @C · xong khi: route riêng tư trả 401 khi thiếu token
- [x] test middleware @C · xong khi: 6 case pass
## Đăng xuất
- [ ] xoá token @B · xong khi: logout xong gọi API bị 401
--- lát 2
## Đăng ký
- [ ] xác thực email · xong khi: link trong mail kích hoạt tài khoản
## Đăng nhập
- [!] refresh token · xong khi: token hết hạn vẫn tự gia hạn
  ! kế hoạch có mà bị dời sang lát 2, cần mày gật
## Dùng app
- [ ] phân quyền admin · xong khi: user thường vào /admin bị 403

## @workers
- A done: xong nền móng + đăng ký
- B blocked: chờ duyệt Bash npm test
- C done: 6/6 test pass

## @cơ chế
┌────────────┐  POST /login   ┌────────────┐  query   ┌─────────┐
│ Form login │ ─────────────▶ │ API /login │ ───────▶ │  users  │
└────────────┘                └─────┬──────┘          └─────────┘
                                    │ ký JWT
                                    ▼
  mọi route khác ◀──────── ┌────────────────┐
                           │ Middleware JWT │
                           └────────────────┘
