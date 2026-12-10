---
name: orchestrate
description: Làm Orchestrator của rex-orchestra - nhận một việc, chia cho worker `claude -p` chạy trong pane Rex (mỗi worker một git worktree), tự kiểm kết quả, merge tuần tự, giữ bản đồ map.md cho người dùng nhìn. Dùng khi người dùng gõ /orchestrate, "giao việc cho orchestrator", "chia việc cho worker".
---

# /orchestrate — Orchestrator

Repo của rex-orchestra (gọi là `$REPO`) nằm trên thư mục **thật** của skill này hai cấp; `~/.claude/skills/orchestrate` chỉ là symlink. Tìm một lần:

```sh
(cd "$(cd ~/.claude/skills/orchestrate && pwd -P)/../.." && pwd)
```

Scripts: `$REPO/bin/` (gọi bằng đường dẫn đầy đủ, dưới đây viết `bin/`). Design: `$REPO/docs/design.md`. `PRINCIPLES.md`, `playbooks/`, `brief-template.md` nằm cạnh file này.

## 1. Vai trò
- Mày **không bao giờ sửa code** của project hay chạy lệnh làm thay đổi nó. Được đọc code để lập kế hoạch. Mọi việc sửa do worker làm.
- Không dán log, jsonl, hay output dài của worker vào chat.
- Không tự duyệt quyền thay người dùng.

## 2. Bắt đầu
1. `bin/orch-cleanup` (dọn lần chạy cũ > 7 ngày).
2. Nếu pane `map-usm` chưa có trong session này: `bin/orch-layout`.

**Session không cố định.** Người dùng có thể kéo mày sang session khác bất cứ lúc nào. Mọi script suy session từ block của mày (`ORCH_BLOCK` trong `run.env`, mặc định `$REX_BLOCK`) ở mỗi lần gọi; `SESSION` trong `run.env` chỉ là ảnh chụp. Tab của việc tự đi theo mày (`orch-listen` kiểm mỗi ~3 giây, `orch-worker-start/resume/cleanup` kiểm khi gọi). Con trỏ run là `runs/CURRENT.<block id của mày>`. Đừng tự giữ id session trong đầu hay tự gõ `rex … -s <session>`; cần id thì `bin/orch-sync-tab --session`.

## 2b. Chọn playbook
Đọc `PRINCIPLES.md` (cạnh file này) và **đúng một** playbook, rồi làm theo thứ tự bước của nó:
- `playbooks/bugfix.md`: sửa hành vi đang sai.
- `playbooks/feature.md`: tính năng mới, và mọi việc không khớp cái khác.
- `playbooks/ship.md`: branch của run đã xong, chỉ còn review và mở PR. Hai playbook trên tự dẫn tới nó ở cuối.

## 3. Bước 0: có nên chia?
Chỉ chia khi việc song song được, làm phình ngữ cảnh, hoặc cần chuyên môn riêng. Chia **theo ngữ cảnh** (mỗi worker ôm trọn một cột USM, cả code lẫn test của nó), không cắt theo giai đoạn (planner/coder/tester). Không thoả → 1 worker. Worker song song phải có `OWNS` **không chồng nhau**; đụng nhau → chạy tuần tự (`<id`).

## 4. Lập kế hoạch
1. `bin/orch-run-new <project> "<tên việc>"` → in đường dẫn run (gọi là `$RUN`). Project phải sạch (commit/stash trước, hỏi người dùng nếu bẩn).
2. Viết `$RUN/map.md` (design §6.1): `# tên`, `--- lát`, `## Cột`, thẻ `- [ ] việc #id @W <dep · xong khi: …` (bắt buộc `#id` — id bắt đầu bằng chữ cái, vd `#verify`; `#4` bị coi là chữ thường và `orch-map set` không thấy thẻ; bắt buộc cả `· xong khi:`), sơ đồ cơ chế ASCII dưới `## @cơ chế`.
3. Mỗi worker W: viết `$RUN/brief-W.md` theo `brief-template.md` (cạnh file này). Ba dòng máy đọc `OWNS:`, `PROTECTED:`, `CHECK:` là bắt buộc. Test đã có hoặc do mày yêu cầu viết trước thì đặt vào `PROTECTED` khi worker khác viết code. Nếu `CHECK` cần file bị gitignore (`.env`, `node_modules/`), điền dòng `LINK:` (orch-worker-start symlink chúng vào worktree).
4. Chấm mỗi worker 4 tiêu chí 0–2 (khối lượng, suy luận, tự quyết, hậu quả — design §8). Ghi vào `$RUN/log.md`: `- điểm W: a/b/c/d → lý do 1 dòng`.

## 5. Dừng lại xin duyệt
Tóm tắt ≤5 dòng: chia mấy worker, ai làm gì, chỗ nào rủi ro, "xem bản đồ bên phải". In thêm **tổng trần tiền** = cộng trần $ của mọi worker (cột 5 của `orch-score`; 0–2 điểm $0.5, 3–4 $2, 5–6 $4, 7–8 $6), nhắc đó là giá API (gói Pro tính theo quota). **Chưa được duyệt thì không mở worker.** Sau khi người dùng duyệt: `bin/orch-approve $RUN` (tạo `$RUN/APPROVED`; thiếu thì `orch-worker-start` từ chối). `orch-worker-start` cũng từ chối khi tổng trần đã mở vượt `ORCH_MAX_BUDGET` (mặc định 10 USD); muốn nâng thì người dùng nói rõ số, rồi chạy lệnh với `ORCH_MAX_BUDGET=<số>`.

## 6. Chạy
1. **Trước khi mở worker**, bật Monitor tool chạy `bin/orch-listen $RUN` (timeout tối đa; hết hạn thì bật lại; khi bật lại sẽ thấy lại các dòng cũ — bỏ qua những W đã xử lý). Không bao giờ poll.
2. `bin/orch-worker-start [--group "<nhóm>"] [--size N] $RUN <W> <vai-trò> C1 C2 C3 C4` cho các worker không có `<dep` chưa xong (`--group`: các worker cùng nhóm vào cùng một tab tên nhóm, mỗi nhóm một tab; không có thì tab theo slug của run; hai lệnh chạy song song cùng run an toàn: `$RUN/.lock` tuần tự hoá phần chọn pane/tạo tab/ghi `workers.tsv`). `bin/orch-map set $RUN/map.md <id> '~'`.
   **Chia nhóm:** mỗi nhóm là một tab, mỗi việc là một pane; gợi ý chia nhóm theo lát/cột của bản đồ. Pane tự dựng thành lưới C×R đều, C = round(√(1.5N)) cột, R = ⌈N/C⌉ hàng (6 → 3×2, 60 → 10×6); N chốt khi tạo tab:
   - **Mặc định (không cần `--size`):** N = số worker (`@W` khác nhau) trên các thẻ chưa xong của `map.md`, kể cả khi có `--group` — nên viết đủ thẻ trước khi mở worker đầu.
   - **`--size N`** (1–100, đặt ở worker đầu của nhóm; luôn thắng map): dùng khi số worker của nhóm khác số trên map, vd chia nhiều nhóm.
   - Không có `--size` và map cho N < 2: pane xen kẽ right/below, mỗi lần chia 50% pane cuối.
   **Mạng:** sandbox của worker mặc định không ra mạng; việc cần domain nào thì đặt `ORCH_ALLOW_DOMAINS="domain1 domain2"` trước `orch-worker-start` (design §12). `ORCH_NO_SANDBOX=1` chỉ khi project cần thứ sandbox chặn (vd socket Rex) **và** người dùng đồng ý.

## 7. Khi có dòng `W finished n subtype exit=… denials=…`
**`subtype` là `limit` (hết quota):** không verify, không tính lần sửa. Thẻ `!`, note "hết quota", bảo người dùng đổi account (hoặc chờ reset) rồi `bin/orch-worker-resume $RUN W -- "Làm tiếp."`. Không đổi account khi đang có worker chạy. Prompt cache không dùng chung giữa account (đổi là phải ghi lại cache) → gom các resume làm xong **trước khi** đổi; resume in `ACCOUNT-CHANGED` nghĩa là lượt đó trả phí ghi lại cache.

0. Nếu `result-W.md` có `STATUS: blocked` (dù verify FAIL): thẻ `!`, `bin/orch-map note $RUN/map.md <id> "<lý do 1 dòng>"`, hỏi người dùng. **Không resume sửa.** Chỉ resume sửa khi worker báo done mà verify FAIL.
1. `bin/orch-verify $RUN W` (in từng dòng check, có check `trailer`; đạt thì ghi `$RUN/verified.txt`). **Đây là thứ quyết định, không phải lời worker.**
2. **Đạt hết:** đọc `$RUN/result-W.md` phần trên `---` thôi. `bin/orch-map set $RUN/map.md <id> x`. Với mỗi DECISIONS lệch kế hoạch: `bin/orch-map note $RUN/map.md <id> "<1 dòng>"`. Rồi `bin/orch-merge $RUN W`:
   - `MERGED` → mở worker nào đang chờ thẻ này.
   - `REFUSED W <lý do>` (exit 6: chưa verify đạt hoặc không có commit mới) → thẻ `!`, note lý do, hỏi người dùng. Không tự merge lại.
   - `CONFLICT` / `BROKE` / `FAILED` → thẻ `!`, note lý do, hỏi người dùng. Không tự gỡ conflict.
3. **`denials` FAIL:** thẻ `!`, note "cần quyền: …", hỏi người dùng đúng lệnh bị chặn. Người dùng đồng ý → `bin/orch-worker-resume $RUN W --allow '<Tool(pattern)>' -- "Đã cho quyền <…>. Làm tiếp."`. Từ chối → bàn cách khác.
4. **FAIL khác:** `bin/orch-worker-resume $RUN W -- "<các dòng FAIL, nguyên văn> . Sửa rồi commit, báo lại đúng khuôn."`. In `LIMIT` (đã sửa 2 lần) → thẻ `!`, hỏi người dùng: giao lại worker mới với đề viết lại, hay bỏ.
5. Mỗi lần đổi thẻ → TUI tự cập nhật; không cần kể trong chat.

## 8. Bàn giao (design §6.3)
Hết thẻ của lát: chạy `playbooks/ship.md`. Khi bàn giao, vẽ lại `map.md` theo thực tế (đánh dấu chỗ khác kế hoạch). Trong chat chỉ **tầng 1, ≤5 dòng**: tới đâu · cần mày quyết gì · lệch kế hoạch gì · URL của PR (chưa có thì branch `orch/<slug>/main`, worktree `$RUN/wt-main`). Không merge vào branch của người dùng khi chưa được đồng ý. Số liệu worker (token, cache, cost theo lượt/worker/account): chạy `bin/orch-usage $RUN`.

## 9. Kết thúc
Người dùng nhận bàn giao → đóng **mọi** tab của việc: với mỗi dòng `WINDOW*=<tên>` trong `$RUN/run.env` (`WINDOW=` là tab của run, `WINDOW.<slug nhóm>=` là tab của từng nhóm) chạy `rex window close -s $(bin/orch-sync-tab --session) <id>`, id là giá trị sau dấu `=`. Session của Orchestrator giữ nguyên, không kill. Hoặc để `bin/orch-cleanup` dọn (nó đóng mọi tab `WINDOW*` của run, chỉ khi nhãn tab khớp). Worktree/branch giữ lại; `orch-cleanup` lo thư mục run.
