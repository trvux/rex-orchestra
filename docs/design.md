# rex-orchestra — Thiết kế

Ngày: 2026-12-08 · Sửa 2026-12-09 (bản 5): pane đều bằng lưới `--size N` và `--ratio` tính trước, Rex không tự cân khi dùng CLI; worker bị cấm trailer đồng tác giả và lệnh ngoài project, xem §5.2 · Trạng thái: đã duyệt 2026-12-09 · Sửa 2026-12-09 (bản 2): worker chạy `claude -p`, xem §3b, §5.3, §7, §9b, §11 · Sửa 2026-12-09 (bản 3): một session Rex duy nhất (của Orchestrator), mỗi lần giao việc là một tab tên theo slug, worker là pane trong tab đó; con trỏ run theo session `runs/CURRENT.<id>`; không tên session nào được viết cứng, xem §1, §5.1, §5.2, §5.3 · Sửa 2026-12-09 (bản 4): session luôn suy từ block của Orchestrator ở mỗi lần gọi (kéo sang session khác vẫn đúng); tab của việc đi theo Orchestrator (`orch-sync-tab`, `orch-listen` kiểm mỗi ~3 giây); con trỏ run theo block Orchestrator `runs/CURRENT.<block id>`; khoá `$run/.lock` khi mở worker, xem §5.2

## 1. Ý định và lý do

Người dùng (fullstack SWE) muốn chỉ giao việc cho **một Orchestrator** — một phiên Claude Code chạy trong pane Rex — và Orchestrator tự chia việc, giao cho các **worker**. Worker là **sub-Claude**: phiên Claude Code thật, chạy trong pane Rex của một tab riêng cho việc đó (nằm trong session của Orchestrator), **không phải** subagent (Agent tool) của Claude Code.

Vì sao không dùng subagent/workflow có sẵn của Claude Code: chúng là **blackbox** với người giao việc. Người dùng muốn **whitebox** như một techlead/PO nắm việc mình giao: hiểu **cơ chế, mảnh ghép, liên kết, luồng chạy**, quyết định nào được đưa ra và vì sao, cái gì bị bỏ — chứ không chỉ "worker A xong". Đồng thời không bị ngợp: 10 worker không được biến thành một output dài thòng.

Sub-Claude trong Rex còn cho: nhảy vào pane gõ tiếp được, resume được, quyền hạn riêng, thấy port.

## 2. Mục tiêu / Không làm / Thất bại nếu

**Mục tiêu**
- Người dùng gõ một việc cho Orchestrator → Orchestrator lập kế hoạch + bản đồ → người dùng duyệt → worker chạy → bàn giao bằng bản đồ.
- Người dùng nhìn một màn hình là biết: việc tới đâu, cần mình quyết gì, hệ thống chạy ra sao.
- Orchestrator thức dậy theo sự kiện, không poll.

**Không làm (bản đầu)**
- Không tối ưu token sâu (đo sau, xem §9).
- Không làm bản web; không chạy trên máy khác (`rex hosts`) — để sau.
- Không gom thành CLI Go hoàn chỉnh — để khi luật ổn định.

**Thất bại nếu** (dù chạy đúng kỹ thuật)
- Người dùng đọc bàn giao mà vẫn không giải thích lại được hệ thống vừa làm.
- Orchestrator dán log/ output dài của worker cho người dùng.
- Worker tự làm việc có hậu quả không đảo ngược được mà không hỏi người dùng.
- Orchestrator tự làm việc thay vì giao (pane Orchestrator phải sạch).

## 3. Sự thật đã kiểm (spike 2026-12-08, Rex 1.0.1, Claude Code 2.1.339)

- Cấp bậc Rex: **session > window (tab) > block (pane)**. Không lẫn pane với session.
- `rex run --json --label … [-s SESSION] [-b BLOCK --split=DIR] -- CMD` tạo pane, trả `block_ids`.
- Claude Code **tự báo trạng thái** cho Rex (không qua hook): `rex block call -b B program_status '{}'` → `working` / `blocked` (có `kind: permission`, `msg: "approve Bash: …"`) / `done`.
- `rex events -s SESSION --json` đẩy `block_event` tên `program_status_changed` kèm `block_id` mỗi khi trạng thái đổi → dùng được làm kênh "worker báo về".
- Methods khác của pane: `process` (đang chạy gì, cwd), `ports`, `program_resume_records` (lệnh `claude --resume <id> …`).
- Lái worker: `rex send -b B 'text'` + `rex send-key -b B Enter`; đọc màn hình: `rex capture -b B`.
- Worker bản gọn chạy được với gói Pro: `claude --model M --effort E --strict-mcp-config --disable-slash-commands --setting-sources project --no-chrome "<đề>"` → ~36.4k token khởi động, so với ~47.4k bản đầy đủ. Vẫn báo trạng thái.
- `claude --bare` **không dùng được** (bỏ OAuth, đòi API key).
- Pane nổi: API `session.new_layer`. Màu riêng pane: `set_theme`.

## 3b. Sự thật đã kiểm cho worker `-p` (2026-12-09, thay phần worker tương tác ở §3)

- `claude -p "<đề>" --output-format stream-json --verbose` chạy được với cờ bản gọn (`--strict-mcp-config --disable-slash-commands --setting-sources project --no-chrome`): khởi động ~13k token (bản tương tác gọn ~36k).
- Dòng cuối stream là `type=result`: `subtype` (`success` / `error_max_turns` / …), `num_turns`, `duration_ms`, `total_cost_usd`, `usage`, `session_id`, `permission_denials[]`, `result` (tin nhắn cuối của worker).
- `--max-turns N` và `--max-budget-usd X` **chỉ chạy với `-p`**. Chạm trần → `exit 1`, `subtype=error_max_turns`.
- `--permission-prompts none`: việc cần hỏi quyền bị **từ chối tự động**, không treo; ghi vào `permission_denials`. Worker vẫn báo thật "chưa làm được".
- **`exit 0` + `subtype=success` KHÔNG có nghĩa là xong việc** (bị từ chối quyền vẫn `success`). Phải kiểm (§11).
- `claude -p --resume <session_id> "<tin mới>" --allowedTools …` nối tiếp đúng phiên, giữ ngữ cảnh.
- Worker `-p` trong pane Rex **không** phát `program_status_changed`; `rex events` chỉ có `process_changed` / `child_exited`. → Bỏ listener `rex events`; tín hiệu xong là tiến trình thoát.
- `claude --worktree` tự tạo `.claude/worktrees/<tên>` và **khoá** worktree theo pid, khoá còn sau khi thoát; repo chính thấy `?? .claude/`. → Không dùng cờ này; orchestrator tự `git worktree add`.
- Chạy thử trọn luồng (giao → worker haiku làm → orchestrator tự kiểm commit, phạm vi file, test không bị sửa, tự chạy test → merge) thành công: 5 lượt, < $0.01.

## 4. Cách dựng (Approaches)

| Cách | Ưu | Nhược | Chọn? |
|---|---|---|---|
| **A. Skill `/orchestrate` + script shell gọi `rex` + TUI Go** | Nhanh nhất; sửa luật = sửa chữ; Claude đọc/sửa được | Script shell kém chặt | **Chọn** |
| B. Luật trong `init.lua` của Rex | Gần Rex, phím tắt tiện | Claude khó đọc/sửa luật; Lua không hợp chấm điểm/giao việc | Không |
| C. CLI Go hoàn chỉnh | Chắc, kiểm thử được | Chậm; đóng khung luật khi chưa ổn | Để sau |

Người dùng giao phần "cách làm" cho Claude; A là lựa chọn của Claude.

## 5. Mô hình hoạt động

### 5.1 Bố cục màn hình (session Orchestrator)
```
┌──────────────────────┬──────────────────────────┐
│                      │  USM (TUI)               │
│   ORCHESTRATOR       ├──────────────────────────┤
│   (Claude)           │  SƠ ĐỒ CƠ CHẾ (TUI)      │
└──────────────────────┴──────────────────────────┘
```
Mở Orchestrator → dựng bố cục này tự động. Worker **không** nằm ở đây.

### 5.2 Mỗi lần giao việc
- **Không** tạo session Rex mới. Mỗi lần giao việc là một **tab** trong session của Orchestrator, tên tab là slug của việc (vd `auth-run`). Mỗi worker một pane trong tab đó, **label theo vai trò** (vd `A-schema`, `B-api`).
- Con trỏ run: `runs/CURRENT.<id>` (id là **block của Orchestrator**, phần sau `block:`) chứa đường dẫn thư mục chạy hiện tại. Khoá theo block vì block giữ nguyên khi người dùng kéo Orchestrator sang session khác. Nhiều phiên `/orchestrate` song song không đè nhau; `orch-layout` truyền `--follow` đúng file của mình; `orch-cleanup` coi run là hiện hành nếu bất kỳ `CURRENT.*` (kể cả file `CURRENT` cũ) trỏ tới.
- **Session suy từ block, mỗi lần gọi.** `ORCH_BLOCK` trong `run.env` (mặc định `$REX_BLOCK`) → `rex window ls -s <block>` cho session hiện tại. `SESSION` trong `run.env` chỉ là ảnh chụp lần đồng bộ cuối. `ORCH_SESSION` (dùng trong test) lệch với session suy ra thì script dừng, báo rõ, không chọn một bên.
- **Tab đi theo Orchestrator.** Kéo window/pane Orchestrator sang session khác giữ nguyên `window_id`/`block_id`, nhưng tab của run ở lại session cũ. `bin/orch-sync-tab <run>` chuyển tab (`rex window move --to`) và cập nhật `SESSION`; `orch-worker-start/resume/cleanup` gọi nó, và `orch-listen` (chạy suốt đời run) chạy nó im lặng nền mỗi ~3 giây, chết cùng `orch-listen`, Rex lỗi tạm thì bỏ qua lượt đó.
- **Nhóm việc = tab.** `orch-worker-start --group <tên>`: worker cùng nhóm vào cùng một tab tên đó (pane dựng theo `--size` nếu có, nếu không thì xen kẽ right/below, xem dòng dưới); không có `--group` thì tab theo slug của run. `run.env` ghi `WINDOW.<slug nhóm>=…`, nhóm mặc định giữ `WINDOW=`. `orch-sync-tab` và `orch-cleanup` xử lý mọi tab của run.
- **Lưới đều (`--size N`).** Rex **không** tự cân lại pane khi dùng `rex run --split`: chia xen kẽ right/below ở 50% từ pane cuối cho pane nhỏ nhất ~1e-18 so với 0.5 diện tích (đo thật, chain 60 pane, không còn nhìn thấy). `orch-worker-start --size N` (N nguyên 1–100, ghi `SIZE.<slug nhóm>=N` vào `run.env` lần đầu tạo tab của nhóm) dựng lưới: C = max(1, round(sqrt(N*1.5))) cột, R = ceil(N/C) hàng (N=6 → 3×2; N=60 → 10×6). `--ratio PCT` là phần của lần chia dành cho pane MỚI. Cột j (j=2..C): chia pane cột cuối `--split=right --ratio 100*(C-j+1)/(C-j+2)`. Hàng k (k=2..R) của một cột: chia pane cuối của cột đó `--split=below --ratio 100*(R-k+1)/(R-k+2)` (cột ít hàng hơn dùng R của chính nó). Worker thứ i (từ 0) vào cột i%C: điền cột trước, rồi hàng. Đo thật (`rex window inspect --json`, diện tích = w*h): 60 pane → lớn nhất/nhỏ nhất ≈ 1.16 lần. Không có `--size`, hoặc tab đã tạo mà thiếu `SIZE`: giữ cách xen kẽ cũ. Trạng thái lưới (`GRIDN.<nhóm>`, `COLS.<nhóm>` = pane cuối của mỗi cột) cũng nằm trong `run.env`.
- **Khoá khi mở worker.** `orch-worker-start` giữ thư mục `$run/.lock` (mkdir nguyên tử; `pid|giờ khởi động` của chủ ghi trong đó; khoá của chủ đã chết, hay pid bị tái dùng, được chiếm lại bằng đổi tên nguyên tử `.lock` → `.lock.dead.<pid>`, không xoá rồi tạo; chờ tối đa 60 giây rồi báo lỗi) quanh chọn anchor, tạo tab, ghi `workers.tsv` và `run.env`: hai lệnh song song không đè nhau. `orch-sync-tab` cũng giữ khoá này (với pid của nó) khi chuyển tab hay ghi `SESSION`, nên vòng nền không chuyển tab giữa lúc `orch-worker-start` đang mở pane. Vòng nền của `orch-listen` tự thoát khi `orch-listen` chết (kể cả SIGKILL) hoặc `run.env` biến mất. `orch-cleanup` chỉ đóng tab khi `rex` còn thấy đúng `window_id` và nhãn tab khớp (slug, hoặc `GROUPNAME.<nhóm>` trong `run.env`); không khớp thì cảnh báo ra stderr, không đóng.
- Một **thư mục chạy** `runs/<YYYY-MM-DD>-<tên-việc>/` chứa:
  - `map.md` — bản đồ (§6), nguồn dữ liệu cho TUI.
  - `brief-<W>.md` — đề giao cho worker W.
  - `result-<W>.md` — kết quả worker W (§7).
  - `log.md` — nhật ký quyết định cho **người** đọc; Orchestrator không đọc lại.

### 5.3 Luồng
1. Người dùng giao việc cho Orchestrator.
2. Orchestrator **bước 0**: có nên chia không? (§8). Không → 1 worker.
3. Orchestrator viết `map.md` dự kiến (USM + cơ chế) + đề giao từng worker + điểm chấm.
4. **Người dùng duyệt** kế hoạch (trên TUI/`map.md`). Chưa duyệt → không mở worker.
5. Orchestrator mở tab của việc (trong session của mình), mở worker `claude -p` bản gọn (model/effort/trần lượt/trần tiền theo §8) trong pane có label; pane in tiến độ dễ đọc, stream gốc ghi vào `<W>.jsonl`.
6. Wrapper của worker ghi một dòng vào `events.tsv` khi bắt đầu và khi thoát. Orchestrator chạy Monitor trên `orch-listen` (đọc `events.tsv`) → chỉ thức dậy khi có dòng mới, không poll.
7. Worker thoát → Orchestrator chạy `orch-verify` (§11). Đạt → sửa thẻ thành `x`, ghi `!` nếu có quyết định/lệch kế hoạch, merge. Không đạt → `--resume` worker kèm lý do, **tối đa 2 lần**; lần 3 → thẻ `[!]`, hỏi người dùng (có thể giao lại cho worker mới với đề viết lại).
8. Worker có `permission_denials`: **luôn hỏi người dùng** (Orchestrator không tự duyệt thay, kể cả hậu quả thấp); người dùng đồng ý → `--resume` kèm `--allowedTools` đúng thứ đó. Thẻ `[!]` trong lúc chờ.
9. Merge **tuần tự**, sau mỗi lần merge chạy lại lệnh kiểm của các worker đã merge trên `wt-main`. Hết thẻ của lát → Orchestrator vẽ lại `map.md` thực tế, đánh dấu chỗ khác kế hoạch, bàn giao (§6.3).
10. Dọn: lần chạy sau xoá thư mục `runs/*` cũ hơn 7 ngày, trừ tên bắt đầu `keep-`. Đóng tab của việc (`rex window close`, tên ghi trong `run.env`) khi người dùng đã nhận bàn giao; session của Orchestrator không bị đóng.

## 6. Bản đồ

### 6.1 Định dạng `map.md` (khoá sớm — TUI phụ thuộc)
```markdown
# auth-run
--- lát 1: MVP
## nền móng
- [x] bảng users + migration @A · xong khi: migrate chạy, có bảng users
## Đăng nhập
- [!] ký JWT @B <users · xong khi: login trả token hợp lệ
  ! B chọn JWT thay vì session, vì không cần lưu state ở server
--- lát 2
## Đăng nhập
- [ ] refresh token · xong khi: token hết hạn vẫn tự gia hạn

## @cơ chế
<sơ đồ ASCII các mảnh và liên kết>
```
- `## X` = cột backbone (bước của người dùng, theo thứ tự luồng). `## nền móng` = việc kỹ thuật không gắn bước nào, làm trước.
- `--- tên` = đường cắt lát (slice).
- Thẻ: `[ ]` chưa · `[~]` đang · `[x]` xong · `[!]` cần người dùng. `@W` worker. `<id` chờ thẻ khác. `· xong khi:` tiêu chí xong (bắt buộc).
- Dòng `!` thụt dưới thẻ = quyết định cần người dùng / lệch kế hoạch.
- `## @cơ chế` = sơ đồ cơ chế ASCII.
- Không dùng JSON (tốn token, người không đọc thô được).

### 6.2 Dạng bản đồ theo loại việc
- Tính năng → USM (mặc định).
- Sửa lỗi → chuỗi triệu chứng → nguyên nhân → cách sửa.
- Research → cây câu hỏi.
(Bản đầu chỉ cần làm tốt USM; hai dạng kia là định hướng.)

### 6.3 Bàn giao theo tầng
1. **Tầng 1 (30 giây):** việc tới đâu + chỉ những gì cần người dùng quyết / lệch kế hoạch. Cái đúng dự tính không kể.
2. **Tầng 2:** mỗi worker/thẻ một dòng.
3. **Tầng 3:** `log.md`, `result-*.md`, pane worker — chỉ mở khi muốn đào. Không bao giờ dán vào chat.
Nếu Orchestrator không tóm được vào tầng 1 → việc đã chia sai.

## 7. Giao kèo worker

**Đề giao (`brief-W.md`) phải có đủ** (theo Anthropic): mục tiêu · ngữ cảnh worker không tự thấy · định dạng kết quả · công cụ/nguồn được dùng · ranh giới không được vượt · "xong khi". Ba mục máy đọc được, mỗi mục một dòng:
```
OWNS: bin/slugify src/auth/        # đường dẫn worker được sửa (file hoặc thư mục /)
PROTECTED: tests/                  # không được sửa, orchestrator diff so với base
CHECK: sh tests/test_slugify.sh    # lệnh "xong khi", orchestrator tự chạy
```
Worker phải commit trên branch của mình. Hết đường (thiếu quyền, test vô lý) → dừng và báo `blocked`, không lách.

**Kết quả** = tin nhắn cuối của worker; wrapper chép `.result` vào `result-W.md`:
```
STATUS: done | blocked | failed
SUMMARY: ≤3 dòng
DECISIONS: mỗi quyết định 1 dòng + vì sao (có thể rỗng)
TEST: <lệnh> -> exit <mã>
COMMIT: <sha hoặc none>
---
chi tiết (Orchestrator chỉ đọc khi cần)
```
Orchestrator chỉ đọc phần trên `---`, và không tin nó: §11 mới là thứ quyết định.

## 8. Chọn số worker, model, effort

**Bước 0 — có nên chia?** Chỉ chia khi: việc song song được, hoặc làm phình ngữ cảnh, hoặc cần chuyên môn riêng. Chia **theo ngữ cảnh** (mỗi worker ôm một cột USM trọn vẹn), không cắt theo tầng/giai đoạn. Không thoả → 1 worker. Orchestrator không bao giờ tự làm.

**Chấm từng worker (0–2 mỗi tiêu chí):**
1. Khối lượng: ≤10 lệnh = 0 · 10–15 = 1 · hơn = 2
2. Suy luận: kiểm tra/trích xuất = 0 · code theo đề rõ = 1 · thiết kế/gỡ lỗi khó = 2
3. Tự quyết: có đường sẵn = 0 · chọn giữa vài cách = 1 · tự định hướng = 2
4. Hậu quả: chỉ đọc = 0 · ghi trong branch/thư mục chạy = 1 · không đảo ngược = 2 (→ `blocked` phải hỏi người dùng)

**Tổng → model + effort + trần:** 0–2 haiku/low/15 lượt/$0.5 · 3–4 sonnet/low/30/$2 · 5–6 sonnet/medium/50/$4 · 7–8 sonnet/high/80/$6. Không dùng opus/max trừ khi người dùng yêu cầu. Trần là lựa chọn của Claude (không nguồn nào cho số), chỉnh sau khi người dùng đo.
Quyền: hậu quả 0–1 → `--permission-mode auto`; hậu quả 2 → `manual`. Luôn `--permission-prompts none` (bị chặn thì vào `permission_denials`, §5.3 bước 8).
Điểm chấm ghi vào `log.md`. Bảng này **là bảng chung** trong `~/.claude/CLAUDE.md` (mục "Giao việc cho agent", từ 2026-12-09) — subagent, sub-Claude và reviewer dùng chung; reviewer tối thiểu sonnet.

Nguồn: Anthropic — multi-agent research system; When to use multi-agent systems; Effort docs; Claude Code workflows & sub-agents docs.

## 9. Còn mở (làm sau lõi)

1. **Đo token sub-Claude** trên lần chạy thật; tối ưu cấu hình worker (cắt tools theo loại việc).
2. **Làm lại UI TUI.** Bản spike (`spike-tui/`) bị người dùng chê khó hiểu: không có câu mở đầu, thứ kém quan trọng nổi nhất, ký hiệu không chú thích, không ra dáng luồng. Cần hỏi người dùng: nhìn vào muốn trả lời câu hỏi gì trước. Phía dưới TUI tách thành pane sơ đồ cơ chế riêng (§5.1).
3. TUI lấy trạng thái worker từ `events.tsv` / `metrics.tsv`; phím `enter` nhảy tới pane worker (`rex focus`).
4. Sau lõi (từ report nghiên cứu, mục "later"): Stop hook trong worker chặn dừng khi CHECK chưa pass · reviewer ngữ cảnh sạch cho diff · phát hiện lặp · trạng thái kiểu A2A · báo "đã merge gì" cho worker sau.

**Phần người dùng tự làm:** chau chuốt TUI (§9.2) và đo token/thời gian worker + orchestrator. Lõi cấp sẵn số liệu worker trong `metrics.tsv` (§11).

## 9b. Quyết định của Claude sau builder check (user soát lại)

- ~~Worker "xong" = `program_status` done + result file~~ → thay bằng: worker "xong" = tiến trình `claude -p` thoát **và** `orch-verify` đạt (§11).
- **Duyệt** (kế hoạch, hậu quả mức 2): user trả lời trong chat Orchestrator. TUI bản đầu **chỉ đọc**.
- **`runs/`** nằm tập trung ở `~/Documents/rex-orchestra/runs/<project>-<YYYY-MM-DD>-<việc>/`, không xả vào repo của user. Dọn 7 ngày chỉ trong thư mục này.
- **Mỗi worker sửa code một git worktree + branch riêng** (`orch/<việc>/<W>`), tách từ branch của lần chạy (`orch/<việc>/main` — git không cho có cả `orch/x` lẫn `orch/x/A`). Chia việc vẫn là cách chính để tránh đụng nhau; worktree là lưới an toàn như mỗi SWE có branch riêng, vì file dùng chung (package.json, lockfile, router, migrations) và git index vẫn va chạm dù đã chia. Worker xong → Orchestrator merge vào `orch/<việc>/main`; conflict → thẻ `[!]` hỏi user, không tự gỡ. Worker chỉ đọc (hậu quả 0) không cần worktree. User đã đồng ý ("theo mày cũng được").
- **Quyền worker: auto mode** (user chọn). Worker hậu quả mức 2 chạy `manual`. Với `-p` không ai trả lời hỏi quyền tại chỗ: bị chặn → người dùng duyệt trong chat → `--resume --allowedTools`.
- **Orchestrator được đọc** code của project đích để lập kế hoạch, **không được sửa**/chạy lệnh thay đổi gì.

## 10. Để người dựng tự quyết

- Ngôn ngữ script (zsh/bash), tên file script, chỗ đặt skill (`~/.claude/skills/orchestrate/`).
- Cách listener đánh thức Orchestrator (Monitor tool / Bash nền) miễn là không poll.

## 11. Kiểm chứng worker (`orch-verify`) và số liệu

Nguồn: report `reports/Quản lý worker cho orchestrator.md` (Anthropic, MAST, ImpossibleBench, CAID, Cognition, OpenAI, GitHub).

Worker thoát → `orch-verify <run> <W>` in từng dòng `<check>\tok|FAIL\t<chi tiết>`, exit 0 chỉ khi tất cả ok:
1. `exit` — mã thoát 0 và `subtype=success` (không chạm trần lượt/tiền).
2. `denials` — `permission_denials` rỗng.
3. `status` — `result-W.md` có `STATUS: done`.
4. `commit` — branch worker có ít nhất 1 commit mới so với base; worktree sạch (không bỏ dở file chưa commit).
5. `scope` — mọi file đổi nằm trong `OWNS`.
6. `protected` — không file nào trong `PROTECTED` bị đổi so với base (chặn kiểu sửa test cho pass).
7. `check` — Orchestrator tự chạy `CHECK` trong worktree worker, exit 0.

Không chạy được dòng nào thì các dòng sau vẫn in, để một lần resume sửa được hết.

Chi tiết sau review #2: diff dùng `--no-renames` (đổi tên file PROTECTED vẫn bị bắt) và tên file không-ASCII giữ nguyên. Worker chỉ đọc (hậu quả 0) chạy thẳng trên checkout của người dùng, nên lúc mở worker ghi dấu vân tay checkout (HEAD + status + diff); verify so lại, khác → `commit FAIL`. Lần chạy cuối của worker còn `started` → `exit FAIL` (không dùng kết quả cũ).

**Số liệu:** wrapper ghi `metrics.tsv` mỗi lần worker chạy (kể cả resume): `W  lần  model  effort  subtype  exit  num_turns  duration_ms  cost_usd  input_tokens  output_tokens  cache_read  cache_create  session_id`. Đây là chỗ người dùng đo worker; token Orchestrator đo từ jsonl phiên của nó (ngoài lõi).
- Thứ tự mở worker khi có phụ thuộc `<id>`.
- TUI: thư viện Go Bubble Tea + Lip Gloss; nghe file đổi bằng cách tuỳ chọn.

## 12. Giới hạn đã biết (2026-12-10)

- **Worker có sandbox, nhưng chưa cô lập hoàn toàn (issue #7, #19).** `orch-worker-exec` chạy `claude -p --settings <run>/<W>.settings.json` với sandbox của Claude Code.
  - Chặn: không có sandbox thì không chạy (`failIfUnavailable`); không cho lệnh thoát sandbox; mạng chỉ tới domain đã mở (mặc định không domain nào); ghi ngoài thư mục làm việc; đọc `~/.ssh`, `~/.aws`, `~/.config/gh` (Read tool) và với lệnh Bash là `~/.npmrc`, `~/.config/gh`, `~/.kube`, `~/.docker`, `~/.git-credentials`; biến `GITHUB_TOKEN`, `GH_TOKEN`, `NPM_TOKEN`.
  - Không chặn: đọc phần còn lại của máy; ghi phần còn lại của `.git` chung (linked worktree tự được ghi, trừ `hooks/` và `config`).
  - Mở domain: `ORCH_ALLOW_DOMAINS="github.com registry.npmjs.org"` (cách nhau dấu cách) khi gọi `orch-worker-start`; resume dùng lại giá trị của pane.
  - Tắt: `ORCH_NO_SANDBOX=1` (không thêm `--settings`); mỗi lần chạy ghi một dòng "sandbox bật/tắt" vào `log.md`.
  - Ngoài sandbox: việc hậu quả 2 vẫn chạy `manual`; trần lượt/tiền; `permission_denials` được kiểm; `orch-verify` chỉ thấy thay đổi trong git.
- **Chi phí chủ yếu ở Orchestrator**, không ở worker (số liệu ở `docs/dogfood-2026-12-10.md`).
