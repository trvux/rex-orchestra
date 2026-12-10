# Playbook: feature

Dùng cho tính năng mới và mọi việc không khớp playbook khác. Số § trỏ vào `../SKILL.md`.

1. **Làm rõ yêu cầu.** Hỏi chỗ mơ hồ; viết ra tiêu chí đạt và cách chạy thử, ghi vào `$RUN/log.md` sau khi tạo run (§4), kèm nguyên văn yêu cầu của người dùng.
   Xong khi: mỗi tiêu chí kiểm được bằng một lệnh hoặc một thao tác cụ thể.
2. **Vẽ bản đồ.** Quyết có chia không (§3), viết `map.md`, brief, điểm (§4).
   Xong khi: mọi tiêu chí đạt nằm trong "xong khi" của ít nhất một thẻ và trong `CHECK` của brief nếu máy kiểm được.
3. **Xin duyệt** (§5).
   Xong khi: người dùng đồng ý và đã chạy `orch-approve`.
4. **Chạy worker** (§6).
   Xong khi: mọi worker đã báo `finished`.
5. **Verify và merge** từng worker (§7).
   Xong khi: mọi thẻ `x`, mọi branch worker đã `MERGED` vào branch của run.
6. **Review độc lập:** làm `ship.md` bước 1–4.
   Xong khi: verdict là PASS.
7. **Ship:** làm `ship.md` từ bước 5.
   Xong khi: đã bàn giao URL của PR.
