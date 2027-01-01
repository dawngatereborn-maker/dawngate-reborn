package guides

import (
	"testing"
	"time"
)

// One list asks about each author once (the answer costs database reads), and the next list asks anew, so a writer or
// moderator taken off shows at once.
func TestListAsksOncePerAuthor(t *testing.T) {
	s, now := newSvc()
	for i := 0; i < 6; i++ {
		*now = now.Add(time.Minute)
		if _, err := s.Save(int64(1+i%2), guide(Public)); err != nil {
			t.Fatal(err)
		}
	}
	asked, writer := map[int64]int{}, true
	s.Writer = func(u int64) bool { asked[u]++; return writer && u == 1 }
	for _, list := range []string{"public", "rec"} {
		clear(asked)
		out, err := s.List(3, "WarlockKnight", "", list)
		want := map[string]int{"public": 6, "rec": 3}[list]
		if err != nil || len(out) != want {
			t.Fatalf("%s: %d guides, want %d (%v)", list, len(out), want, err)
		}
		if asked[1] != 1 || asked[2] != 1 {
			t.Errorf("%s: asked %v, want each author once", list, asked)
		}
		n := 0
		for _, g := range out {
			if g.Badge == WriterBadge {
				n++
			}
		}
		if n != 3 {
			t.Errorf("%s: %d badges, want 3", list, n)
		}
	}
	writer = false
	if out, _ := s.List(3, "WarlockKnight", "", "rec"); len(out) != 0 {
		t.Errorf("%d recommended after the writer was taken off", len(out))
	}
}
