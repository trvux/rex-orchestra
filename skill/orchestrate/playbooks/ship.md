# Playbook: ship

Đưa branch của run qua người kiểm độc lập rồi mở PR. Dùng sau khi mọi worker đã merge.

1. **Viết `$RUN/review.md`:** nguyên văn yêu cầu gốc của người dùng, cách chạy thử, tiêu chí đạt. Không kể mày đã làm thế nào — reviewer phải có ngữ cảnh sạch.
   Xong khi: người chưa biết gì về run đọc file là kiểm được.
2. **Mở reviewer:** `bin/orch-review $RUN`. Nó chạy worker `R<n>` (sonnet, không sửa code) trên worktree riêng tại HEAD của branch run, và in block id.
   Xong khi: có block id.
3. **Đợi** dòng `R<n> finished` từ `orch-listen`. Không poll. Reviewer không đi qua `orch-verify` / `orch-merge`.
   Xong khi: thấy dòng đó. Nếu là `limit` thì xử lý hết quota như §7 của `../SKILL.md`.
4. **Lấy kết quả:** `bin/orch-review $RUN --collect`. Nó ghi `$RUN/verdict` (verdict và sha đã kiểm).
   - exit 0 (PASS) → bước 5.
   - exit 1 (FAIL) → đọc phần lý do của reviewer, giao worker sửa (brief mới, verify và merge như thường; thêm trần tiền thì theo §5), rồi quay lại bước 2. Tối đa 2 vòng sửa; vẫn FAIL thì hỏi người dùng.
   - exit 2 (chưa có kết quả, không có dòng `VERDICT`, hoặc reviewer đã sửa file) → không coi là PASS; báo người dùng lý do.

   Xong khi: verdict là PASS.
5. **Mở PR:** `bin/orch-ship $RUN`. Nó push branch run lên `orch/<slug>`, tạo PR và in URL. In `REFUSED` (exit 6: chưa PASS, hoặc branch đã đổi sau khi kiểm) → quay lại bước 2 nếu branch đổi, còn lại hỏi người dùng. Không tự push hay tạo PR bằng tay để lách.
   Xong khi: có URL của PR.
6. **Bàn giao** theo §8 của `../SKILL.md`, kèm URL. **Hỏi người dùng trước khi merge PR, tag, hay deploy.**
   Xong khi: người dùng đã nhận bàn giao.
