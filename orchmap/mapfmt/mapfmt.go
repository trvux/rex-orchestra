// Package mapfmt reads and edits the orchestrator's map.md (design §6.1).
package mapfmt

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"regexp"
	"strings"
)

// Card is one story card: "- [s] text #id @W <dep · done when: done".
type Card struct {
	Status rune // ' ' todo, '~' working, 'x' done, '!' needs user
	ID     string
	Text   string
	Worker string
	Dep    string
	Done   string
	Notes  []string
	Slice  int
	Line   int // 0-based line index in the source
}

type Column struct {
	Name  string
	Cards []*Card
}

type Map struct {
	Title  string
	Slices []string
	Cols   []*Column
	Mech   []string
}

const Foundation = "foundation"
const doneSep = " · done when:"

var (
	ErrNoCard    = errors.New("no card with that #id")
	ErrBadStatus = errors.New("status must be one of ' ', '~', 'x', '!'")
	cardRe       = regexp.MustCompile(`^- \[(.)\] (.*)$`)
	idRe         = regexp.MustCompile(`^#[A-Za-z][A-Za-z0-9_-]*$`) // "#12" stays text
	workerRe     = regexp.MustCompile(`^@[A-Z][A-Za-z0-9_-]*$`)    // "@mention" stays text
	depRe        = regexp.MustCompile(`^<[A-Za-z][A-Za-z0-9_-]*$`) // "<script>" stays text
)

// Parse reads a map.md. Unknown lines are ignored; it never fails on content.
func Parse(r io.Reader) (*Map, error) {
	m := &Map{Slices: []string{"slice 1"}}
	cols := map[string]*Column{}
	var cur *Column
	var last *Card
	section := "" // "", "skip", "mech"
	sliceHasCards := false

	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	for n := 0; sc.Scan(); n++ {
		line := strings.TrimRight(sc.Text(), "\r")
		t := strings.TrimSpace(line)
		if section == "mech" {
			// the mechanism diagram is opaque: only another "## @" header leaves it
			switch {
			case strings.HasPrefix(t, "## @workers"):
				section = "skip"
			case strings.HasPrefix(t, "## @"):
			case t != "":
				m.Mech = append(m.Mech, line)
			}
			continue
		}
		switch {
		case strings.HasPrefix(t, "# "):
			m.Title = strings.TrimPrefix(t, "# ")
			continue
		case strings.HasPrefix(t, "## @workers"):
			section = "skip"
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
			last = nil
			continue
		}
		if section == "skip" {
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
			last = nil
			continue
		}
		if c := parseCard(t); c != nil && cur != nil {
			c.Slice, c.Line = len(m.Slices)-1, n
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

func parseCard(t string) *Card {
	mm := cardRe.FindStringSubmatch(t)
	if mm == nil {
		return nil
	}
	c := &Card{Status: []rune(mm[1])[0]}
	body := mm[2]
	if i := strings.Index(body, doneSep); i >= 0 {
		c.Done = strings.TrimSpace(body[i+len(doneSep):])
		body = body[:i]
	}
	var words []string
	for _, w := range strings.Fields(body) {
		switch {
		case c.Worker == "" && workerRe.MatchString(w):
			c.Worker = w[1:]
		case c.Dep == "" && depRe.MatchString(w):
			c.Dep = w[1:]
		case c.ID == "" && idRe.MatchString(w):
			c.ID = w[1:]
		default:
			words = append(words, w)
		}
	}
	c.Text = strings.Join(words, " ")
	return c
}

// cardLine returns the line index of the first card with the given id, as Parse sees it,
// so a card hidden from the view (inside the diagram, before any column) is never edited.
func cardLine(src []byte, id string) int {
	m, err := ParseBytes(src)
	if err != nil {
		return -1
	}
	for _, c := range m.Cols {
		for _, k := range c.Cards {
			if k.ID == id {
				return k.Line
			}
		}
	}
	return -1
}

// SetStatus changes the status char of card #id, leaving every other byte as is.
func SetStatus(src []byte, id string, status rune) ([]byte, error) {
	if !strings.ContainsRune(" ~x!", status) {
		return nil, ErrBadStatus
	}
	lines := strings.Split(string(src), "\n")
	i := cardLine(src, id)
	if i < 0 {
		return nil, fmt.Errorf("%w: #%s", ErrNoCard, id)
	}
	l := lines[i]
	j := strings.Index(l, "- [")
	r := []rune(l[j+3:])
	lines[i] = l[:j+3] + string(status) + string(r[1:])
	return []byte(strings.Join(lines, "\n")), nil
}

// AddNote inserts "  ! note" after card #id and its existing note lines.
func AddNote(src []byte, id string, note string) ([]byte, error) {
	lines := strings.Split(string(src), "\n")
	i := cardLine(src, id)
	if i < 0 {
		return nil, fmt.Errorf("%w: #%s", ErrNoCard, id)
	}
	k := i + 1
	for k < len(lines) && strings.HasPrefix(strings.TrimSpace(lines[k]), "!") {
		k++
	}
	note = strings.ReplaceAll(note, "\n", " ")
	if strings.HasSuffix(lines[i], "\r") {
		note += "\r"
	}
	out := append([]string{}, lines[:k]...)
	out = append(out, "  ! "+note)
	out = append(out, lines[k:]...)
	return []byte(strings.Join(out, "\n")), nil
}

// ParseBytes is a convenience wrapper.
func ParseBytes(b []byte) (*Map, error) { return Parse(bytes.NewReader(b)) }
