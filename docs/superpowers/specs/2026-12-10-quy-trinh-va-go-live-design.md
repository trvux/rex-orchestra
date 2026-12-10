# Quy trình chuẩn và go-live — thiết kế (người dùng duyệt 2026-12-10)

## Ý định
1 người (đưa yêu cầu) – 1 Orchestrator – m worker → sản phẩm go-live được. Dự án open-source, người khác fork và đóng góp được. Trước mắt chỉ Rex + Claude.

## Cách đã chọn
Giữ lõi zsh + skill hiện tại, thêm quy trình và người kiểm độc lập. Đã cân và để sau: viết lõi Go với adapter nhiều LLM (làm lại sau khi quy trình ổn); chỉ thêm dashboard (người dùng vẫn phải tự lái).

## Đợt 1 — quy trình (học từ pstack của Lauren Tan, MIT, viết lại, ghi công)
Nguồn: https://github.com/cursor/plugins/tree/main/pstack
- `skill/orchestrate/PRINCIPLES.md`: ~10 nguyên lý áp dụng được (prove it works, fix root causes, sequence verifiable units, test behavior, boundary discipline, idempotent operations, subtract before add, guard the context window, never block on the human for reversible work, encode lessons in structure).
- 3 playbook: feature, bug fix, ship. Orchestrator chọn một và đi đúng từng bước.
- Người kiểm độc lập: `orch-review <run>` mở worker ngữ cảnh sạch (tối thiểu sonnet), không viết code, chạy thử bản gộp như người dùng, trả `VERDICT: PASS|FAIL` gắn với commit đã kiểm.
- Ship: `orch-ship <run>` chỉ đẩy branch + mở PR khi có PASS cho đúng HEAD. Merge, tag, deploy, xoá dữ liệu, force push luôn hỏi người dùng.

## Đợt 2 — go-live repo
- Bỏ đường dẫn cứng `~/Documents/rex-orchestra` (bin/_orch-common, SKILL.md); cài một dòng.
- README, LICENSE MIT, CONTRIBUTING (issue → branch → PR → CI → review), mẫu issue/PR.
- CI GitHub cho phần test không cần Rex. Tag v0.1.0.
- Chuyển public: bước cuối, hỏi người dùng trước.

## Xong khi
Một người lạ clone, cài, giao một yêu cầu, nhận được PR đã qua người kiểm độc lập.

## Để sau
Adapter LLM khác, lõi Go, dashboard.
