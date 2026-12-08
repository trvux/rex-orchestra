package main

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"
	"orchmap/mapfmt"
	"orchmap/view"
)

// load reads the follow file (first line = active map path) and parses that map.
// No follow file, empty, or unreadable map -> nil map (renders the "no job" placeholder).
func load(follow string) (*mapfmt.Map, string) {
	b, err := os.ReadFile(follow)
	if err != nil {
		return nil, ""
	}
	path := strings.TrimSpace(strings.SplitN(string(b), "\n", 2)[0])
	if path == "" {
		return nil, ""
	}
	if fi, e := os.Stat(path); e == nil && fi.IsDir() {
		path = filepath.Join(path, "map.md")
	}
	src, err := os.ReadFile(path)
	if err != nil {
		return nil, path
	}
	m, _ := mapfmt.ParseBytes(src)
	return m, path
}

func cmdView(a []string) error {
	fs := flag.NewFlagSet("view", flag.ContinueOnError)
	mode := fs.String("mode", "usm", "usm|mech")
	follow := fs.String("follow", "", "file whose first line is the active map.md path")
	once := fs.Bool("once", false, "print one frame and exit")
	width := fs.Int("width", 100, "width for --once")
	if err := fs.Parse(a); err != nil {
		return err
	}
	if *follow == "" {
		return fmt.Errorf("view: --follow is required")
	}
	if *mode != "usm" && *mode != "mech" {
		return fmt.Errorf("view: --mode must be usm or mech")
	}
	if *once {
		m, _ := load(*follow)
		fmt.Println(view.Render(m, *mode, *width, ""))
		return nil
	}
	md := &tui{follow: *follow, mode: *mode}
	md.reload()
	_, err := tea.NewProgram(md, tea.WithAltScreen()).Run()
	return err
}

type tickMsg time.Time

type tui struct {
	follow, mode string
	m            *mapfmt.Map
	inF          bool // selection is in the foundation row
	col, row     int  // col: lane index (or foundation index); row: flat grid row
	key          string
	w            int
}

func tick() tea.Cmd {
	return tea.Tick(500*time.Millisecond, func(t time.Time) tea.Msg { return tickMsg(t) })
}

func (t *tui) reload() {
	t.m, _ = load(t.follow)
	t.clamp()
}

// flat returns grid rows (slices concatenated) in the order view.grid draws them.
func flat(l view.Layout) [][]*mapfmt.Card {
	var rows [][]*mapfmt.Card
	for _, b := range l.Blocks {
		rows = append(rows, b...)
	}
	return rows
}

// nearest returns the row closest to row (ties go up) holding a card in col, or -1.
func nearest(rows [][]*mapfmt.Card, col, row int) int {
	best := -1
	for r := range rows {
		if col < 0 || col >= len(rows[r]) || rows[r][col] == nil {
			continue
		}
		if best < 0 || abs(r-row) < abs(best-row) {
			best = r
		}
	}
	return best
}

func abs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

func (t *tui) card(l view.Layout, rows [][]*mapfmt.Card) *mapfmt.Card {
	if t.inF {
		if t.col >= 0 && t.col < len(l.Found) {
			return l.Found[t.col]
		}
		return nil
	}
	if t.row >= 0 && t.row < len(rows) && t.col >= 0 && t.col < len(rows[t.row]) {
		return rows[t.row][t.col]
	}
	return nil
}

// clamp keeps the selection valid after the map changed: same card if still
// there (found by key), else the nearest valid cell, else the first card.
func (t *tui) clamp() {
	l := view.LayoutOf(t.m)
	rows := flat(l)
	if c := t.card(l, rows); c != nil && view.Key(c) == t.key {
		return
	}
	if t.key != "" {
		for i, c := range l.Found {
			if view.Key(c) == t.key {
				t.inF, t.col, t.row = true, i, 0
				return
			}
		}
		for r := range rows {
			for i, c := range rows[r] {
				if c != nil && view.Key(c) == t.key {
					t.inF, t.col, t.row = false, i, r
					return
				}
			}
		}
	}
	if t.inF && len(l.Found) > 0 {
		t.col = max(0, min(t.col, len(l.Found)-1))
		t.key = view.Key(l.Found[t.col])
		return
	}
	t.inF = false
	for d := 0; d < len(l.Lanes); d++ {
		for _, c := range []int{t.col - d, t.col + d} {
			if r := nearest(rows, c, t.row); r >= 0 {
				t.col, t.row, t.key = c, r, view.Key(rows[r][c])
				return
			}
		}
	}
	if len(l.Found) > 0 {
		t.inF, t.col, t.row = true, 0, 0
		t.key = view.Key(l.Found[0])
		return
	}
	t.col, t.row, t.key = 0, 0, ""
}

func (t *tui) sel() string { return t.key }

// move applies one arrow step (dc,dr in {-1,0,1}) over the drawn grid.
func (t *tui) move(dc, dr int) {
	l := view.LayoutOf(t.m)
	rows := flat(l)
	t.clamp()
	if t.key == "" {
		return
	}
	if t.inF {
		switch {
		case dc != 0:
			t.col = max(0, min(t.col+dc, len(l.Found)-1))
		case dr > 0:
			for d := 0; d < len(l.Lanes); d++ {
				for _, c := range []int{t.col - d, t.col + d} {
					if r := nearest(rows, c, 0); r >= 0 {
						t.inF, t.col, t.row = false, c, r
						t.clamp2(l, rows)
						return
					}
				}
			}
		}
		t.clamp2(l, rows)
		return
	}
	switch {
	case dc != 0:
		for c := t.col + dc; c >= 0 && c < len(l.Lanes); c += dc {
			if r := nearest(rows, c, t.row); r >= 0 {
				t.col, t.row = c, r
				break
			}
		}
	case dr != 0:
		for r := t.row + dr; r >= 0 && r < len(rows); r += dr {
			if rows[r][t.col] != nil {
				t.row = r
				t.clamp2(l, rows)
				return
			}
		}
		if dr < 0 && len(l.Found) > 0 {
			t.inF, t.col = true, min(t.col, len(l.Found)-1)
		}
	}
	t.clamp2(l, rows)
}

func (t *tui) clamp2(l view.Layout, rows [][]*mapfmt.Card) {
	if c := t.card(l, rows); c != nil {
		t.key = view.Key(c)
	}
}

func (t *tui) Init() tea.Cmd { return tick() }

func (t *tui) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		t.w = msg.Width
	case tickMsg:
		t.reload()
		return t, tick()
	case tea.KeyMsg:
		switch msg.String() {
		case "q", "ctrl+c":
			return t, tea.Quit
		case "left", "h":
			t.move(-1, 0)
		case "right", "l":
			t.move(1, 0)
		case "up", "k":
			t.move(0, -1)
		case "down", "j":
			t.move(0, 1)
		}
	}
	return t, nil
}

func (t *tui) View() string {
	if t.w == 0 {
		return ""
	}
	sel := ""
	if t.mode == "usm" {
		sel = t.sel()
	}
	return view.Render(t.m, t.mode, t.w, sel)
}
