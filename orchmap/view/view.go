// Package view renders a map as text: the USM grid or the mechanism diagram.
// Visual polish is the user's job (design §9.2); this keeps it correct and width-safe.
package view

import (
	"fmt"
	"strings"

	"github.com/charmbracelet/lipgloss"
	"orchmap/mapfmt"
)

const Empty = "No jobs running."

var (
	cGreen  = lipgloss.Color("#7ee787")
	cAmber  = lipgloss.Color("#f2cc60")
	cBlue   = lipgloss.Color("#79c0ff")
	cGray   = lipgloss.Color("#6e7681")
	cText   = lipgloss.Color("#e6edf3")
	cBorder = lipgloss.Color("#30363d")

	sTitle  = lipgloss.NewStyle().Bold(true).Foreground(cText)
	sDim    = lipgloss.NewStyle().Foreground(cGray)
	sHead   = lipgloss.NewStyle().Bold(true).Foreground(cBlue)
	sSel    = lipgloss.NewStyle().Background(lipgloss.Color("#1f6feb")).Foreground(lipgloss.Color("#ffffff"))
	sBox    = lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).BorderForeground(cBorder).Padding(0, 1)
	sAlert  = lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).BorderForeground(cAmber).Padding(0, 1)
	sAmberB = lipgloss.NewStyle().Foreground(cAmber).Bold(true)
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
	if w <= 0 {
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

// Key identifies a card for selection: its #id, else its text.
func Key(c *mapfmt.Card) string {
	if c.ID != "" {
		return c.ID
	}
	return c.Text
}

// Render draws the map at the given total width. sel is a card Key to highlight.
func Render(m *mapfmt.Map, mode string, width int, sel string) string {
	W := max(width-2, 20)
	var parts []string
	if m == nil {
		parts = []string{sDim.Render(Empty)}
	} else if mode == "mech" {
		// cut, never wrap: a wrapped ASCII diagram is unreadable
		inner := W - 4
		lines := make([]string, len(m.Mech))
		for i, l := range m.Mech {
			lines[i] = pad(trunc(l, inner), inner)
		}
		parts = []string{sBox.Render(sHead.Render(pad("MECHANISM DIAGRAM", inner)) + "\n\n" + strings.Join(lines, "\n"))}
	} else {
		parts = usm(m, W, sel)
	}
	out := lipgloss.NewStyle().Padding(0, 1).Render(strings.Join(parts, "\n"))
	// hard guarantee: no line wider than width (long mechanism lines, many foundation cards)
	lines := strings.Split(out, "\n")
	for i, l := range lines {
		if lipgloss.Width(l) > width {
			lines[i] = lipgloss.NewStyle().MaxWidth(width).Render(l)
		}
	}
	return strings.Join(lines, "\n")
}

func usm(m *mapfmt.Map, W int, sel string) []string {
	total, done, need := 0, 0, 0
	var selected *mapfmt.Card
	var alerts []string
	for _, c := range m.Cols {
		for _, k := range c.Cards {
			total++
			switch k.Status {
			case 'x':
				done++
			case '!':
				need++
			}
			if sel != "" && Key(k) == sel {
				selected = k
			}
			for _, n := range k.Notes {
				alerts = append(alerts, sAmberB.Render("⚠ "+k.Text)+sDim.Render(" — ")+n)
			}
		}
	}
	right := fmt.Sprintf("%s %d/%d   %s %d", icon('x'), done, total, icon('!'), need)
	left := sTitle.Render("◆ " + trunc(m.Title, W-lipgloss.Width(right)-3))
	parts := []string{pad(left, W-lipgloss.Width(right)) + right, grid(m, W, selected)}

	if c := selected; c != nil {
		lines := []string{icon(c.Status) + " " + sTitle.Render(c.Text)}
		var meta []string
		if c.Worker != "" {
			meta = append(meta, "worker "+c.Worker)
		}
		if c.Dep != "" {
			meta = append(meta, "waiting on "+c.Dep)
		}
		if c.Slice < len(m.Slices) {
			meta = append(meta, m.Slices[c.Slice])
		}
		lines = append(lines, sDim.Render(strings.Join(meta, " · ")))
		if c.Done != "" {
			lines = append(lines, "done when: "+c.Done)
		}
		parts = append(parts, sBox.Width(W-2).Render(strings.Join(lines, "\n")))
	}
	if len(alerts) > 0 {
		parts = append(parts, sAlert.Width(W-2).Render(sAmberB.Render("NEEDS YOU")+"\n"+strings.Join(alerts, "\n")))
	}
	parts = append(parts, sDim.Render(trunc("←→↑↓ select card · q quit", W)))
	return parts
}

// Layout is the card order of the usm grid, shared by drawing and navigation.
type Layout struct {
	Lanes  []*mapfmt.Column
	Found  []*mapfmt.Card     // foundation row cards
	HasF   bool               // a foundation column exists
	Blocks [][][]*mapfmt.Card // [slice][row][lane]; nil = empty cell
}

// LayoutOf computes the grid layout of m (nil map -> empty layout).
func LayoutOf(m *mapfmt.Map) Layout {
	var l Layout
	if m == nil {
		return l
	}
	for _, c := range m.Cols {
		if c.Name == mapfmt.Foundation {
			l.Found, l.HasF = c.Cards, true
		} else {
			l.Lanes = append(l.Lanes, c)
		}
	}
	for s := range m.Slices {
		per := make([][]*mapfmt.Card, len(l.Lanes))
		rows := 0
		for i, c := range l.Lanes {
			for _, card := range c.Cards {
				if card.Slice == s {
					per[i] = append(per[i], card)
				}
			}
			rows = max(rows, len(per[i]))
		}
		blk := make([][]*mapfmt.Card, rows)
		for r := range blk {
			blk[r] = make([]*mapfmt.Card, len(l.Lanes))
			for i := range l.Lanes {
				if r < len(per[i]) {
					blk[r][i] = per[i][r]
				}
			}
		}
		l.Blocks = append(l.Blocks, blk)
	}
	return l
}

func grid(m *mapfmt.Map, W int, sel *mapfmt.Card) string {
	lay := LayoutOf(m)
	lanes := lay.Lanes
	n := max(1, len(lanes))
	cw := max((W-(n-1))/n, 4)
	gap := sDim.Render("│")

	cell := func(k *mapfmt.Card, w int) string {
		badge := ""
		if k.Worker != "" {
			badge = " " + k.Worker
		}
		bw := lipgloss.Width(badge)
		if k == sel {
			return sSel.Render(pad(trunc("▸ "+k.Text, w-bw), w-bw) + badge)
		}
		txt := pad(trunc(k.Text, w-2-bw), w-2-bw)
		return icon(k.Status) + " " + textStyle(k.Status).Render(txt) + sDim.Render(badge)
	}

	var out []string
	var hs []string
	for _, c := range lanes {
		hs = append(hs, sHead.Render(pad(trunc(strings.ToUpper(c.Name), cw), cw)))
	}
	out = append(out, strings.Join(hs, " "))
	out = append(out, sDim.Render(strings.Repeat("─", W)))

	if lay.HasF {
		var fs []string
		for _, k := range lay.Found {
			fs = append(fs, cell(k, min(W-12, 40)))
		}
		out = append(out, sDim.Render(mapfmt.Foundation+" ")+strings.Join(fs, "  "))
		out = append(out, sDim.Render(strings.Repeat("┄", W)))
	}

	for s, name := range m.Slices {
		label := " " + trunc(name, W-4) + " "
		if s > 0 {
			side := (W - lipgloss.Width(label)) / 2
			out = append(out, sDim.Render(strings.Repeat("═", side)+label+strings.Repeat("═", W-side-lipgloss.Width(label))))
		} else {
			out = append(out, sDim.Render(label))
		}
		for _, row := range lay.Blocks[s] {
			var line []string
			for _, card := range row {
				if card != nil {
					line = append(line, cell(card, cw))
				} else {
					line = append(line, strings.Repeat(" ", cw))
				}
			}
			out = append(out, strings.Join(line, gap))
		}
	}
	return strings.Join(out, "\n")
}
