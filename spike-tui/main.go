// SPIKE (throwaway): live viewer for an orchestrator story map written in markdown.
package main

import (
	"bufio"
	"fmt"
	"os"
	"regexp"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

// ---------- data ----------

type Card struct {
	Status rune // ' ' todo, '~' working, 'x' done, '!' needs you
	Text   string
	Worker string
	Dep    string
	Done   string
	Notes  []string
	Slice  int
}

type Column struct {
	Name  string
	Cards []*Card
}

type Map struct {
	Title   string
	Slices  []string
	Cols    []*Column
	Workers []string
	Mech    []string
}

const foundation = "nền móng"

var cardRe = regexp.MustCompile(`^- \[(.)\] (.*)$`)

func parse(path string) (*Map, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	m := &Map{Slices: []string{"lát 1"}}
	cols := map[string]*Column{}
	var cur *Column
	var last *Card
	section := "" // "", "workers", "mech"
	sliceHasCards := false

	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := sc.Text()
		t := strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(t, "# "):
			m.Title = strings.TrimPrefix(t, "# ")
			continue
		case strings.HasPrefix(t, "## @workers"):
			section = "workers"
			continue
		case strings.HasPrefix(t, "## @"):
			section = "mech"
			continue
		case strings.HasPrefix(t, "## "):
			section = ""
			name := strings.TrimPrefix(t, "## ")
			if cols[name] == nil {
				cols[name] = &Column{Name: name}
				m.Cols = append(m.Cols, cols[name])
			}
			cur = cols[name]
			continue
		}
		switch section {
		case "workers":
			if strings.HasPrefix(t, "- ") {
				m.Workers = append(m.Workers, strings.TrimPrefix(t, "- "))
			}
			continue
		case "mech":
			if t != "" {
				m.Mech = append(m.Mech, line)
			}
			continue
		}
		if strings.HasPrefix(t, "---") {
			name := strings.TrimSpace(strings.TrimLeft(t, "-"))
			if !sliceHasCards {
				m.Slices[len(m.Slices)-1] = name
			} else {
				m.Slices = append(m.Slices, name)
				sliceHasCards = false
			}
			continue
		}
		if mm := cardRe.FindStringSubmatch(t); mm != nil && cur != nil {
			c := &Card{Status: []rune(mm[1])[0], Slice: len(m.Slices) - 1}
			body := mm[2]
			if i := strings.Index(body, " · xong khi:"); i >= 0 {
				c.Done = strings.TrimSpace(body[i+len(" · xong khi:"):])
				body = body[:i]
			}
			var words []string
			for _, w := range strings.Fields(body) {
				switch {
				case strings.HasPrefix(w, "@"):
					c.Worker = w[1:]
				case strings.HasPrefix(w, "<"):
					c.Dep = w[1:]
				default:
					words = append(words, w)
				}
			}
			c.Text = strings.Join(words, " ")
			cur.Cards = append(cur.Cards, c)
			last = c
			sliceHasCards = true
			continue
		}
		if strings.HasPrefix(t, "!") && last != nil {
			last.Notes = append(last.Notes, strings.TrimSpace(strings.TrimPrefix(t, "!")))
		}
	}
	return m, sc.Err()
}

// ---------- styles ----------

var (
	cGreen  = lipgloss.Color("#7ee787")
	cAmber  = lipgloss.Color("#f2cc60")
	cBlue   = lipgloss.Color("#79c0ff")
	cGray   = lipgloss.Color("#6e7681")
	cText   = lipgloss.Color("#e6edf3")
	cBorder = lipgloss.Color("#30363d")

	sTitle   = lipgloss.NewStyle().Bold(true).Foreground(cText)
	sDim     = lipgloss.NewStyle().Foreground(cGray)
	sHead    = lipgloss.NewStyle().Bold(true).Foreground(cBlue)
	sSel     = lipgloss.NewStyle().Background(lipgloss.Color("#1f6feb")).Foreground(lipgloss.Color("#ffffff"))
	sBox     = lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).BorderForeground(cBorder).Padding(0, 1)
	sAlert   = lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).BorderForeground(cAmber).Padding(0, 1)
	sBadge   = lipgloss.NewStyle().Foreground(cGray)
	sAmber   = lipgloss.NewStyle().Foreground(cAmber)
	sAmberB  = lipgloss.NewStyle().Foreground(cAmber).Bold(true)
	sSliceLn = lipgloss.NewStyle().Foreground(cGray)
)

func icon(s rune) string {
	switch s {
	case 'x':
		return lipgloss.NewStyle().Foreground(cGreen).Render("✓")
	case '!':
		return lipgloss.NewStyle().Foreground(cAmber).Render("⚠")
	case '~':
		return lipgloss.NewStyle().Foreground(cBlue).Render("◐")
	default:
		return sDim.Render("·")
	}
}

func textStyle(s rune) lipgloss.Style {
	switch s {
	case 'x':
		return lipgloss.NewStyle().Foreground(cText)
	case '!':
		return lipgloss.NewStyle().Foreground(cAmber)
	case '~':
		return lipgloss.NewStyle().Foreground(cBlue)
	default:
		return sDim
	}
}

func trunc(s string, w int) string {
	if w <= 1 {
		return ""
	}
	if lipgloss.Width(s) <= w {
		return s
	}
	r := []rune(s)
	for len(r) > 0 && lipgloss.Width(string(r))+1 > w {
		r = r[:len(r)-1]
	}
	return string(r) + "…"
}

func pad(s string, w int) string {
	if d := w - lipgloss.Width(s); d > 0 {
		return s + strings.Repeat(" ", d)
	}
	return s
}

// ---------- model ----------

type tickMsg time.Time

type model struct {
	path       string
	mod        time.Time
	m          *Map
	err        error
	col, row   int
	w, h       int
	mech       bool
	flash      string
	lastReload time.Time
}

func tick() tea.Cmd {
	return tea.Tick(500*time.Millisecond, func(t time.Time) tea.Msg { return tickMsg(t) })
}

func (md *model) reload() {
	st, err := os.Stat(md.path)
	if err != nil {
		md.err = err
		return
	}
	if !st.ModTime().After(md.mod) && md.m != nil {
		return
	}
	md.mod = st.ModTime()
	m, err := parse(md.path)
	md.m, md.err = m, err
	md.lastReload = time.Now()
	md.clamp()
}

func (md *model) clamp() {
	if md.m == nil || len(md.m.Cols) == 0 {
		return
	}
	md.col = max(0, min(md.col, len(md.m.Cols)-1))
	n := len(md.m.Cols[md.col].Cards)
	md.row = max(0, min(md.row, n-1))
}

func (md *model) selected() *Card {
	if md.m == nil || len(md.m.Cols) == 0 {
		return nil
	}
	cs := md.m.Cols[md.col].Cards
	if md.row < len(cs) {
		return cs[md.row]
	}
	return nil
}

func (md model) Init() tea.Cmd { return tick() }

func (md model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		md.w, md.h = msg.Width, msg.Height
	case tickMsg:
		md.reload()
		return md, tick()
	case tea.KeyMsg:
		md.flash = ""
		switch msg.String() {
		case "q", "ctrl+c":
			return md, tea.Quit
		case "left", "h":
			md.col--
		case "right", "l":
			md.col++
		case "up", "k":
			md.row--
		case "down", "j":
			md.row++
		case "m":
			md.mech = !md.mech
		case "enter":
			if c := md.selected(); c != nil && c.Worker != "" {
				md.flash = fmt.Sprintf("(spike) bản thật sẽ nhảy tới pane của worker %s bằng rex focus", c.Worker)
			}
		}
		md.clamp()
	}
	return md, nil
}

func (md model) View() string {
	if md.err != nil {
		return "lỗi: " + md.err.Error()
	}
	if md.m == nil || md.w == 0 {
		return "đang đọc…"
	}
	m := md.m
	W := md.w - 2

	// header
	total, done, need := 0, 0, 0
	for _, c := range m.Cols {
		for _, k := range c.Cards {
			total++
			if k.Status == 'x' {
				done++
			}
			if k.Status == '!' {
				need++
			}
		}
	}
	right := fmt.Sprintf("%s %d/%d   %s %d", icon('x'), done, total, icon('!'), need)
	left := sTitle.Render("◆ "+m.Title) + sDim.Render("  · cập nhật "+md.lastReload.Format("15:04:05"))
	header := pad(left, W-lipgloss.Width(right)) + right

	var body string
	if md.mech {
		body = sBox.Width(W-2).Render(sHead.Render("SƠ ĐỒ CƠ CHẾ") + "\n\n" + strings.Join(m.Mech, "\n"))
	} else {
		body = md.grid(W)
	}

	// alerts
	var alerts []string
	for _, c := range m.Cols {
		for _, k := range c.Cards {
			for _, n := range k.Notes {
				alerts = append(alerts, sAmberB.Render("⚠ "+k.Text)+sDim.Render(" — ")+n)
			}
		}
	}
	alertBox := ""
	if len(alerts) > 0 {
		alertBox = sAlert.Width(W-2).Render(sAmberB.Render("CẦN MÀY") + "\n" + strings.Join(alerts, "\n"))
	}

	// detail of selected card
	detail := ""
	if c := md.selected(); c != nil && !md.mech {
		lines := []string{icon(c.Status) + " " + sTitle.Render(c.Text)}
		meta := []string{}
		if c.Worker != "" {
			meta = append(meta, "worker "+c.Worker)
		}
		if c.Dep != "" {
			meta = append(meta, "chờ "+c.Dep)
		}
		meta = append(meta, m.Slices[c.Slice])
		lines = append(lines, sDim.Render(strings.Join(meta, " · ")))
		if c.Done != "" {
			lines = append(lines, "xong khi: "+c.Done)
		}
		detail = sBox.Width(W-2).Render(strings.Join(lines, "\n"))
	}

	// workers
	var ws []string
	for _, w := range m.Workers {
		col := cGray
		switch {
		case strings.Contains(w, "blocked"):
			col = cAmber
		case strings.Contains(w, "working"):
			col = cBlue
		case strings.Contains(w, "done"):
			col = cGreen
		}
		ws = append(ws, lipgloss.NewStyle().Foreground(col).Render("●")+" "+w)
	}
	workers := lipgloss.NewStyle().Width(W).Render(strings.Join(ws, "   "))

	help := sDim.Render("←→↑↓ chọn thẻ · enter tới pane worker · m sơ đồ cơ chế · q thoát")
	if md.flash != "" {
		help = sAmber.Render(md.flash)
	}

	parts := []string{header, body}
	if detail != "" {
		parts = append(parts, detail)
	}
	if alertBox != "" {
		parts = append(parts, alertBox)
	}
	parts = append(parts, workers, help)
	return lipgloss.NewStyle().Padding(0, 1).Render(strings.Join(parts, "\n"))
}

func (md model) grid(W int) string {
	m := md.m
	var lanes []*Column
	var found *Column
	for _, c := range m.Cols {
		if c.Name == foundation {
			found = c
		} else {
			lanes = append(lanes, c)
		}
	}
	sel := md.selected()
	n := max(1, len(lanes))
	cw := (W - (n - 1)) / n
	gap := sDim.Render("│")

	cell := func(k *Card, w int) string {
		badge := ""
		if k.Worker != "" {
			badge = " " + k.Worker
		}
		txt := trunc(k.Text, w-2-len(badge))
		s := icon(k.Status) + " " + textStyle(k.Status).Render(pad(txt, w-2-len(badge))) + sBadge.Render(badge)
		if k == sel {
			s = sSel.Render(pad("▸ "+txt, w-len(badge)) + badge)
		}
		return s
	}

	var out []string
	// backbone header
	var hs []string
	for _, c := range lanes {
		hs = append(hs, sHead.Render(pad(trunc(strings.ToUpper(c.Name), cw), cw)))
	}
	out = append(out, strings.Join(hs, " "))
	out = append(out, sDim.Render(strings.Repeat("─", W)))

	// foundation row
	if found != nil {
		var fs []string
		for _, k := range found.Cards {
			fs = append(fs, cell(k, min(W-12, 40)))
		}
		out = append(out, sDim.Render("nền móng ")+strings.Join(fs, "  "))
		out = append(out, sDim.Render(strings.Repeat("┄", W)))
	}

	for s, name := range m.Slices {
		if s > 0 || true {
			label := " " + name + " "
			side := (W - lipgloss.Width(label)) / 2
			if s > 0 {
				out = append(out, sSliceLn.Render(strings.Repeat("═", side)+label+strings.Repeat("═", W-side-lipgloss.Width(label))))
			} else {
				out = append(out, sSliceLn.Render(label))
			}
		}
		rows := 0
		for _, c := range lanes {
			k := 0
			for _, card := range c.Cards {
				if card.Slice == s {
					k++
				}
			}
			rows = max(rows, k)
		}
		for r := 0; r < rows; r++ {
			var line []string
			for _, c := range lanes {
				var here []*Card
				for _, card := range c.Cards {
					if card.Slice == s {
						here = append(here, card)
					}
				}
				if r < len(here) {
					line = append(line, cell(here[r], cw))
				} else {
					line = append(line, strings.Repeat(" ", cw))
				}
			}
			out = append(out, strings.Join(line, gap))
		}
	}
	return strings.Join(out, "\n")
}

func main() {
	path := "map.md"
	if len(os.Args) > 1 {
		path = os.Args[1]
	}
	md := model{path: path}
	md.reload()
	if _, err := tea.NewProgram(md, tea.WithAltScreen()).Run(); err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
}
