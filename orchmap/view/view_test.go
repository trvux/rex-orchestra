package view

import (
	"os"
	"strings"
	"testing"

	"github.com/charmbracelet/lipgloss"
	"orchmap/mapfmt"
)

func full(t *testing.T) *mapfmt.Map {
	t.Helper()
	b, err := os.ReadFile("../mapfmt/testdata/full.md")
	if err != nil {
		t.Fatal(err)
	}
	m, err := mapfmt.ParseBytes(b)
	if err != nil {
		t.Fatal(err)
	}
	return m
}

func checkWidth(t *testing.T, out string, w int) {
	t.Helper()
	for i, l := range strings.Split(out, "\n") {
		if lipgloss.Width(l) > w {
			t.Errorf("line %d width %d > %d: %q", i, lipgloss.Width(l), w, l)
		}
	}
}

func TestUSM(t *testing.T) {
	for _, w := range []int{60, 90, 140} {
		out := Render(full(t), "usm", w, "jwt")
		for _, want := range []string{"ĐĂNG NHẬP", "CẦN MÀY", "ký JWT"} {
			if !strings.Contains(out, want) {
				t.Errorf("w=%d missing %q", w, want)
			}
		}
		checkWidth(t, out, w)
	}
}

func TestMech(t *testing.T) {
	out := Render(full(t), "mech", 90, "")
	if !strings.Contains(out, "SƠ ĐỒ CƠ CHẾ") || !strings.Contains(out, "Middleware JWT") {
		t.Error(out)
	}
	checkWidth(t, out, 90)
}

func TestEmpty(t *testing.T) {
	for _, mode := range []string{"usm", "mech"} {
		if out := Render(nil, mode, 80, ""); !strings.Contains(out, "Chưa có việc nào đang chạy.") {
			t.Errorf("%s: %q", mode, out)
		}
	}
}

func TestEmptyCellsAlign(t *testing.T) {
	// "Đăng xuất" has 1 card in slice 1, others have more: every grid row must have equal width.
	out := Render(full(t), "usm", 100, "")
	ws := map[int]int{}
	for _, l := range strings.Split(out, "\n") {
		if strings.Contains(l, "│") {
			ws[lipgloss.Width(l)]++
		}
	}
	if len(ws) != 1 {
		t.Errorf("grid rows have differing widths: %v", ws)
	}
}

func TestMechNoWrap(t *testing.T) {
	m := full(t)
	out := Render(m, "mech", 50, "")
	// box: top border, title, blank, mech lines, bottom border
	if got, want := len(strings.Split(out, "\n")), len(m.Mech)+4; got != want {
		t.Errorf("mech wrapped: %d lines, want %d\n%s", got, want, out)
	}
	checkWidth(t, out, 50)
}
