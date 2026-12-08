package main

import (
	"os"
	"path/filepath"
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
