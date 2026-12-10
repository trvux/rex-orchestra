package mapfmt

import (
	"bytes"
	"errors"
	"os"
	"reflect"
	"strings"
	"testing"
)

func load(t *testing.T) []byte {
	t.Helper()
	b, err := os.ReadFile("testdata/full.md")
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func find(m *Map, id string) *Card {
	for _, c := range m.Cols {
		for _, k := range c.Cards {
			if k.ID == id || k.Text == id {
				return k
			}
		}
	}
	return nil
}

func TestParseFull(t *testing.T) {
	m, err := Parse(bytes.NewReader(load(t)))
	if err != nil {
		t.Fatal(err)
	}
	if m.Title != "auth-run" {
		t.Errorf("title %q", m.Title)
	}
	if !reflect.DeepEqual(m.Slices, []string{"slice 1: MVP", "slice 2"}) {
		t.Errorf("slices %q", m.Slices)
	}
	var names []string
	for _, c := range m.Cols {
		names = append(names, c.Name)
	}
	want := []string{"foundation", "Sign up", "Log in", "Use app", "Log out"}
	if !reflect.DeepEqual(names, want) {
		t.Errorf("cols %q", names)
	}
	j := find(m, "jwt")
	if j == nil {
		t.Fatal("no #jwt")
	}
	if j.Status != '!' || j.Worker != "B" || j.Dep != "users" || j.Done != "login returns a valid token" || j.Slice != 0 || j.Text != "sign JWT" {
		t.Errorf("jwt %+v", j)
	}
	if !reflect.DeepEqual(j.Notes, []string{"B chose JWT over sessions: no state to store on the server"}) {
		t.Errorf("notes %q", j.Notes)
	}
	if r := find(m, "refresh token"); r == nil || r.Slice != 1 {
		t.Errorf("refresh %+v", r)
	}
	if len(m.Mech) == 0 {
		t.Error("no mech")
	}
	for _, l := range m.Mech {
		if strings.Contains(l, "@workers") || strings.HasPrefix(l, "- A done") {
			t.Errorf("workers section leaked into mech: %q", l)
		}
	}
}

func TestParseBareCard(t *testing.T) {
	m, err := Parse(strings.NewReader("## Cột\n- [ ] làm gì đó có dấu\n"))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Cols) != 1 || len(m.Cols[0].Cards) != 1 {
		t.Fatalf("%+v", m)
	}
	c := m.Cols[0].Cards[0]
	if c.Text != "làm gì đó có dấu" || c.ID != "" || c.Worker != "" || c.Done != "" || c.Status != ' ' {
		t.Errorf("%+v", c)
	}
}

func TestSetStatus(t *testing.T) {
	src := load(t)
	out, err := SetStatus(src, "jwt", 'x')
	if err != nil {
		t.Fatal(err)
	}
	a, b := strings.Split(string(src), "\n"), strings.Split(string(out), "\n")
	if len(a) != len(b) {
		t.Fatal("line count changed")
	}
	diff := 0
	for i := range a {
		if a[i] != b[i] {
			diff++
			if !strings.HasPrefix(a[i], "- [!] sign JWT") || b[i] != strings.Replace(a[i], "- [!]", "- [x]", 1) {
				t.Errorf("bad change %q -> %q", a[i], b[i])
			}
		}
	}
	if diff != 1 {
		t.Errorf("%d lines changed", diff)
	}
}

func TestSetStatusUnknown(t *testing.T) {
	out, err := SetStatus(load(t), "nope", 'x')
	if !errors.Is(err, ErrNoCard) || out != nil {
		t.Errorf("err %v out %v", err, out != nil)
	}
}

func TestSetStatusBad(t *testing.T) {
	if _, err := SetStatus(load(t), "jwt", '?'); !errors.Is(err, ErrBadStatus) {
		t.Errorf("err %v", err)
	}
}

func TestAddNote(t *testing.T) {
	out, err := AddNote(load(t), "jwt", "merge conflict in routes.ts")
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(string(out), "\n")
	for i, l := range lines {
		if strings.HasPrefix(l, "- [!] sign JWT") {
			if lines[i+2] != "  ! merge conflict in routes.ts" {
				t.Errorf("note at wrong place: %q", lines[i+1:i+3])
			}
			return
		}
	}
	t.Error("card not found")
}

func TestAddNoteUnknown(t *testing.T) {
	if _, err := AddNote(load(t), "nope", "x"); !errors.Is(err, ErrNoCard) {
		t.Errorf("err %v", err)
	}
}

// review #1 findings
func TestMechIsOpaque(t *testing.T) {
	m, _ := Parse(strings.NewReader("# t\n## A\n- [ ] a #a\n## @mechanism\n# not title\n## not a column\n- [ ] #b not a card\n"))
	if m.Title != "t" || len(m.Cols) != 1 || len(m.Mech) != 3 {
		t.Errorf("title %q cols %d mech %q", m.Title, len(m.Cols), m.Mech)
	}
	if _, err := SetStatus([]byte("## @mechanism\n- [ ] #b x\n"), "b", 'x'); !errors.Is(err, ErrNoCard) {
		t.Errorf("card in mech editable: %v", err)
	}
}

func TestTokens(t *testing.T) {
	m, _ := Parse(strings.NewReader("## A\n- [ ] #a fix issue #12 for @mention <script> @B <dep1 #b\n"))
	c := m.Cols[0].Cards[0]
	if c.ID != "a" || c.Worker != "B" || c.Dep != "dep1" || c.Text != "fix issue #12 for @mention <script> #b" {
		t.Errorf("%+v", c)
	}
}

func TestCardOutsideColumnNotEditable(t *testing.T) {
	src := []byte("- [ ] x #a\n## A\n")
	m, _ := ParseBytes(src)
	if len(m.Cols) != 1 || len(m.Cols[0].Cards) != 0 {
		t.Errorf("%+v", m.Cols)
	}
	if _, err := SetStatus(src, "a", 'x'); !errors.Is(err, ErrNoCard) {
		t.Errorf("parse drops it but set edits it: %v", err)
	}
}

func TestAddNoteCRLF(t *testing.T) {
	out, err := AddNote([]byte("## A\r\n- [ ] a #a\r\n"), "a", "hi")
	if err != nil || string(out) != "## A\r\n- [ ] a #a\r\n  ! hi\r\n" {
		t.Errorf("%q %v", out, err)
	}
}
