# Brief cho worker <W> — <vai trò>

## Mục tiêu
<1–3 câu: làm gì, cho ai dùng>

## Ngữ cảnh mày không tự thấy
<quyết định đã chốt, interface với worker khác, quy ước của project, file nên đọc trước>

## Phạm vi (máy đọc — giữ đúng 3 dòng này)
OWNS: <đường dẫn được sửa, cách nhau dấu cách; thư mục kết thúc bằng />
PROTECTED: <đường dẫn cấm sửa, vd tests/ ; để trống nếu không có>
CHECK: <một lệnh shell; exit 0 nghĩa là xong>
LINK: <tuỳ chọn: file/thư mục bị gitignore cần có trong worktree, vd `.env node_modules/`; orch-worker-start symlink từ project vào>

## Công cụ / nguồn được dùng
<lệnh được chạy, tài liệu được đọc; không thêm dependency trừ khi ghi ở đây>

## Ranh giới
- Chỉ sửa file trong OWNS. Không sửa PROTECTED, kể cả khi test có vẻ sai: dừng và báo.
- Commit trên branch hiện tại khi xong. Không push, không merge.
- Không ghi `Co-Authored-By` (hay trailer đồng tác giả nào) vào commit message.
- Bị chặn quyền, thiếu thông tin, hay test vô lý → dừng, báo `STATUS: blocked`. Không lách.

## Xong khi
`CHECK` exit 0 và đã commit.

## Kết quả (tin nhắn cuối cùng, đúng khuôn)
STATUS: done | blocked | failed
SUMMARY: ≤3 dòng
DECISIONS: mỗi quyết định 1 dòng + vì sao (có thể rỗng)
TEST: <lệnh> -> exit <mã>
COMMIT: <sha hoặc none>
---
<chi tiết nếu cần>
