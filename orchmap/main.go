// orchmap: read, edit and show the orchestrator's map.md.
//
//	orchmap set  <map.md> <id> <status>   status: todo|~|x|!  (or a single char)
//	orchmap note <map.md> <id> <text...>
//	orchmap view --mode usm|mech --follow <CURRENT> [--once] [--width N]
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"orchmap/mapfmt"
)

func main() {
	if len(os.Args) < 2 {
		usage()
	}
	var err error
	switch os.Args[1] {
	case "set":
		err = cmdEdit(os.Args[2:], 3, func(src []byte, a []string) ([]byte, error) {
			st := a[2]
			if st == "todo" || st == "" {
				st = " "
			}
			if len([]rune(st)) != 1 {
				return nil, mapfmt.ErrBadStatus
			}
			return mapfmt.SetStatus(src, a[1], []rune(st)[0])
		})
	case "note":
		err = cmdEdit(os.Args[2:], 3, func(src []byte, a []string) ([]byte, error) {
			return mapfmt.AddNote(src, a[1], strings.Join(a[2:], " "))
		})
	case "view":
		err = cmdView(os.Args[2:])
	default:
		usage()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "orchmap:", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, "usage: orchmap set <map.md> <id> <status> | note <map.md> <id> <text> | view --mode usm|mech --follow <file> [--once] [--width N]")
	os.Exit(2)
}

// cmdEdit applies f to the file a[0] and rewrites it atomically; on error the file is untouched.
func cmdEdit(a []string, min int, f func([]byte, []string) ([]byte, error)) error {
	if len(a) < min {
		usage()
	}
	path := a[0]
	a[1] = strings.TrimPrefix(a[1], "#")
	src, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	out, err := f(src, a)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".orchmap-*")
	if err != nil {
		return err
	}
	if _, err := tmp.Write(out); err != nil {
		tmp.Close()
		os.Remove(tmp.Name())
		return err
	}
	tmp.Close()
	return os.Rename(tmp.Name(), path)
}
