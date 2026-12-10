package main

import (
	tea "github.com/charmbracelet/bubbletea"
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestLoadDirOrFile(t *testing.T) {
	d := t.TempDir()
	mp := filepath.Join(d, "map.md")
	os.WriteFile(mp, []byte("# T\n"), 0o644)
	for _, target := range []string{d, mp} {
		f := filepath.Join(d, "CURRENT")
		os.WriteFile(f, []byte(target+"\n"), 0o644)
		m, p := load(f)
		if m == nil || p != mp {
			t.Fatalf("target %s: m=%v p=%s", target, m, p)
		}
	}
}

const navMap = `# nav
--- slice 1
## foundation
- [x] f1 #f1
- [x] f2 #f2
## L1
- [ ] a1 #a1
- [ ] a2 #a2
## L2
- [ ] b1 #b1
## L3
- [ ] c1 #c1
--- slice 2
## L1
- [ ] a3 #a3
## L2
- [ ] b2 #b2
- [ ] b3 #b3
`

func newTUI(t *testing.T, src string) *tui {
	d := t.TempDir()
	mp := filepath.Join(d, "map.md")
	os.WriteFile(mp, []byte(src), 0o644)
	f := filepath.Join(d, "CURRENT")
	os.WriteFile(f, []byte(d+"\n"), 0o644)
	u := &tui{follow: f, mode: "usm", w: 100}
	u.reload()
	return u
}

func press(u *tui, k ...string) {
	for _, s := range k {
		var msg tea.KeyMsg
		switch s {
		case "up":
			msg = tea.KeyMsg{Type: tea.KeyUp}
		case "down":
			msg = tea.KeyMsg{Type: tea.KeyDown}
		case "left":
			msg = tea.KeyMsg{Type: tea.KeyLeft}
		default:
			msg = tea.KeyMsg{Type: tea.KeyRight}
		}
		u.Update(msg)
	}
}

func TestNavGridOrder(t *testing.T) {
	u := newTUI(t, navMap)
	// grid: slice1 rows: [a1 b1 c1] [a2 . .]; slice2 rows: [a3 b2 .] [. b3 .]
	if u.sel() != "a1" {
		t.Fatalf("start %q", u.sel())
	}
	var got []string
	for _, k := range []string{"right", "right", "right", "left", "left", "left"} {
		press(u, k)
		got = append(got, u.sel())
	}
	want := []string{"b1", "c1", "c1", "b1", "a1", "a1"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("horizontal %v want %v", got, want)
	}
	// column A down through slice boundary, clamp at the end
	got = nil
	for i := 0; i < 4; i++ {
		press(u, "down")
		got = append(got, u.sel())
	}
	if want := []string{"a2", "a3", "a3", "a3"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("down A %v want %v", got, want)
	}
	// a3 -> right -> b2 -> down b3 -> right: c has no cell nearby below, c1 is nearest
	press(u, "right")
	if u.sel() != "b2" {
		t.Fatalf("got %q", u.sel())
	}
	press(u, "down", "right")
	if u.sel() != "c1" {
		t.Fatalf("short column clamp: %q", u.sel())
	}
	// a2 (row 1) -> right: B has b1 at row0 / b2 at row2 -> tie goes up
	u2 := newTUI(t, navMap)
	press(u2, "down", "right")
	if u2.sel() != "b1" {
		t.Fatalf("tie: %q", u2.sel())
	}
}

func TestNavFoundation(t *testing.T) {
	u := newTUI(t, navMap)
	press(u, "up")
	if u.sel() != "f1" {
		t.Fatalf("up to foundation: %q", u.sel())
	}
	press(u, "right", "right", "up")
	if u.sel() != "f2" {
		t.Fatalf("foundation walk/clamp: %q", u.sel())
	}
	press(u, "left")
	if u.sel() != "f1" {
		t.Fatalf("%q", u.sel())
	}
	press(u, "down")
	if u.sel() != "a1" {
		t.Fatalf("down from foundation: %q", u.sel())
	}
	press(u, "up", "right", "down")
	if u.sel() != "b1" {
		t.Fatalf("%q", u.sel())
	}
}

func TestNavVisitsEveryCard(t *testing.T) {
	u := newTUI(t, navMap)
	seen := map[string]bool{u.sel(): true}
	for _, k := range []string{"right", "right", "left", "left", "down", "down", "right", "down", "up", "up", "up", "left"} {
		press(u, k)
		seen[u.sel()] = true
	}
	for _, id := range []string{"f1", "f2", "a1", "a2", "a3", "b1", "b2", "b3", "c1"} {
		if !seen[id] {
			t.Errorf("never reached %s", id)
		}
	}
}

func TestNavNilAndReload(t *testing.T) {
	u := &tui{follow: "/nonexistent", mode: "usm", w: 80}
	u.reload()
	press(u, "up", "down", "left", "right")
	if u.sel() != "" || u.View() == "" {
		t.Fatalf("nil map: %q", u.sel())
	}
	// selection follows its card when the map changes; removal clamps safely
	u = newTUI(t, navMap)
	press(u, "down", "down")
	if u.sel() != "a3" {
		t.Fatal(u.sel())
	}
	os.WriteFile(filepath.Join(filepath.Dir(u.follow), "map.md"), []byte("# x\n--- slice 1\n## L1\n- [ ] z #z\n"), 0o644)
	u.reload()
	if u.sel() != "z" {
		t.Fatalf("after shrink: %q", u.sel())
	}
	press(u, "down", "right", "up")
	if u.sel() != "z" {
		t.Fatal(u.sel())
	}
	// map with only foundation
	os.WriteFile(filepath.Join(filepath.Dir(u.follow), "map.md"), []byte("# x\n--- slice 1\n## foundation\n- [ ] f #f\n"), 0o644)
	u.reload()
	press(u, "down", "left", "right")
	if u.sel() != "f" {
		t.Fatalf("foundation only: %q", u.sel())
	}
}
