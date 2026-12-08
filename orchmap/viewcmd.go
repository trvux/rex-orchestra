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
	col, row     int
	w            int
}

func tick() tea.Cmd {
	return tea.Tick(500*time.Millisecond, func(t time.Time) tea.Msg { return tickMsg(t) })
}

func (t *tui) reload() {
	t.m, _ = load(t.follow)
	t.clamp()
}

func (t *tui) clamp() {
	if t.m == nil {
		return
	}
	var lanes []*mapfmt.Column
	for _, c := range t.m.Cols {
		lanes = append(lanes, c)
	}
	if len(lanes) == 0 {
		return
	}
	t.col = max(0, min(t.col, len(lanes)-1))
	t.row = max(0, min(t.row, len(lanes[t.col].Cards)-1))
}

func (t *tui) sel() string {
	if t.m == nil || len(t.m.Cols) == 0 || t.row >= len(t.m.Cols[t.col].Cards) {
		return ""
	}
	return view.Key(t.m.Cols[t.col].Cards[t.row])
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
			t.col--
		case "right", "l":
			t.col++
		case "up", "k":
			t.row--
		case "down", "j":
			t.row++
		}
		t.clamp()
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
