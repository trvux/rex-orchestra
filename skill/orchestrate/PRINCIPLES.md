# Nguyên lý

Áp dụng cho Orchestrator và mọi worker. Orchestrator đưa nguyên lý liên quan vào brief, vì worker không tự thấy file này.

1. **Chứng minh là nó chạy (prove it works).** Chỉ coi là xong khi có lệnh đã chạy thật và kết quả của nó: `CHECK` exit 0, `orch-verify` đạt, chạy thử đúng như người dùng sẽ dùng. Lời "đã xong" của worker không tính.
2. **Sửa tận gốc (fix root causes).** Gặp lỗi thì tìm ra vì sao nó xảy ra, nói được bằng một câu, rồi sửa ở đó. Không thêm retry, bắt rồi nuốt exception, hay đặc cách input để test xanh.
3. **Chia thành đơn vị kiểm được, làm theo thứ tự (sequence verifiable units).** Mỗi thẻ có "xong khi" kiểm được bằng máy. Verify và merge xong cái trước mới mở cái phụ thuộc vào nó.
4. **Test hành vi, không test cách cài đặt (test behavior).** Test gọi vào giao diện công khai và so kết quả nhìn thấy được. Đổi ruột mà giữ hành vi thì test vẫn phải xanh.
5. **Giữ kỷ luật ở ranh giới (boundary discipline).** Kiểm dữ liệu tại chỗ nó đi vào (input người dùng, file, mạng, tiến trình khác), bên trong thì tin. Worker chỉ sửa trong `OWNS`; interface giữa hai worker ghi vào cả hai brief trước khi mở.
6. **Chạy lại không hỏng (idempotent).** Script và bước nào cũng có thể bị ngắt rồi chạy lại: kiểm trạng thái trước khi làm, đã làm rồi thì bỏ qua, ghi file theo kiểu nguyên tử.
7. **Bớt trước khi thêm (subtract before you add).** Trước khi viết mới, tìm xem xoá hoặc dùng lại cái có sẵn có giải quyết được không. Không thêm dependency, tuỳ chọn, lớp trừu tượng mà việc này chưa cần.
8. **Giữ ngữ cảnh gọn (guard the context window).** Chỉ đọc phần cần. Log và output dài để trong file, chỉ đưa kết luận và đường dẫn vào chat. Việc làm phình ngữ cảnh thì giao worker.
9. **Việc đảo ngược được thì đừng đứng chờ người (never block on the human).** Tự chọn, ghi quyết định lại, làm tiếp phần không phụ thuộc. Dừng hỏi ở chỗ khó đảo ngược hoặc ra bên ngoài (merge, tag, deploy, tiền, bảo mật) và ở những cổng duyệt mà skill quy định.
10. **Biến bài học thành cấu trúc (encode lessons in structure).** Lỗi lặp lại thì chặn bằng test, check trong script, hoặc dòng trong template brief. Lời nhắc trong chat sẽ mất.

---
Ý tưởng lấy từ pstack của Lauren Tan (giấy phép MIT), https://github.com/cursor/plugins/tree/main/pstack — nội dung ở đây được viết lại.
