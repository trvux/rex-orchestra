# Playbook: bugfix

Dùng khi có hành vi đang sai. Số § trỏ vào `../SKILL.md`. Bản đồ, brief, duyệt, chạy, verify, merge theo §4–§7.

1. **Tái hiện bằng test fail.** Ghi lại triệu chứng, hành vi đúng, các bước gây lỗi. Giao worker T chỉ viết test, không sửa code. `CHECK` của T phải còn đúng sau khi lỗi được sửa (vd file test tồn tại và đúng cú pháp), vì `orch-merge` chạy lại nó ở các lần merge sau. Merge T, rồi tự chạy test trong `$RUN/wt-main`.
   Xong khi: test fail đúng vì triệu chứng đó, không phải vì lỗi setup. Không tái hiện được → hỏi người dùng, không sửa mò.
2. **Tìm gốc.** Đọc code, lần từ test fail ngược về nguyên nhân. Cần chạy thử nhiều thì giao một worker chỉ đọc.
   Xong khi: nói được một câu "lỗi vì …, ở `file:dòng`", giải thích được mọi triệu chứng.
3. **Giao worker sửa.** Brief ghi nguyên nhân ở bước 2; file test của T nằm trong `PROTECTED`; `CHECK` chạy test đó cùng các test liên quan.
   Xong khi: worker báo `finished`.
4. **Verify và merge.**
   Xong khi: `MERGED`, test tái hiện xanh trên branch của run.
5. **Review độc lập:** làm `ship.md` bước 1–4.
   Xong khi: verdict là PASS.
6. **Ship:** làm `ship.md` từ bước 5.
   Xong khi: đã bàn giao URL của PR.
