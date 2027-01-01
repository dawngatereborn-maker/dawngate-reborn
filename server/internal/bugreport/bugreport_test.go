package bugreport

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func testStore(t *testing.T) (*Store, *time.Time) {
	now := time.Date(2027, 1, 1, 12, 0, 0, 0, time.UTC)
	return &Store{Dir: filepath.Join(t.TempDir(), "bug-reports"), Version: "1.2", Now: func() time.Time { return now },
		NameOf: func(u int64) string { return fmt.Sprintf("Player%d", u) }}, &now
}

func sent(key string) Sent {
	return Sent{What: "The ring stayed blue.", Where: "match", Match: 7, Key: key}
}

func TestAddKeepsAndNumbers(t *testing.T) {
	s, _ := testStore(t)
	var kept []Report
	s.Kept = func(r Report) { kept = append(kept, r) }
	in := sent("a")
	in.What, in.Before = "  The ring\u202e stayed\x00 blue.\r\nReally. ", "I\tdied."
	n, err := s.Add(1, in)
	if err != nil || n != 1 {
		t.Fatalf("number %d, %v", n, err)
	}
	b, err := os.ReadFile(filepath.Join(s.Dir, FileName(1)))
	if err != nil {
		t.Fatal(err)
	}
	var got Report
	want := Report{Number: 1, Time: "2027-01-01T12:00:00Z", Player: "Player1", User: 1, Version: "1.2", Where: "match",
		What: "The ring stayed blue.\nReally.", Before: "I died.", Match: 7}
	if err := json.Unmarshal(b, &got); err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("kept %+v, %v\nwant %+v", got, err, want)
	}
	// the same report again: the same number, no second file, nobody told twice
	if n, err := s.Add(1, in); n != 1 || err != nil {
		t.Errorf("sent twice: %d, %v", n, err)
	}
	// another player's key is another report; the numbers go on after a restart, also over a gap
	if n, err := s.Add(2, in); n != 2 || err != nil {
		t.Errorf("another player: %d, %v", n, err)
	}
	os.WriteFile(filepath.Join(s.Dir, FileName(127)), nil, 0o600)
	s2 := &Store{Dir: s.Dir, Now: s.Now}
	if n, err := s2.Add(1, sent("b")); n != 128 || err != nil {
		t.Errorf("after a restart: %d, %v", n, err)
	}
	if len(kept) != 2 || !reflect.DeepEqual(kept[0], want) {
		t.Errorf("told of %+v", kept)
	}
}

func TestAddRefuses(t *testing.T) {
	s, now := testStore(t)
	for name, f := range map[string]func(*Sent){
		"short":         func(r *Sent) { r.What = "  broken      " },
		"long":          func(r *Sent) { r.What = strings.Repeat("x", MostWhat+1) },
		"long before":   func(r *Sent) { r.Before = strings.Repeat("x", MostBefore+1) },
		"no such place": func(r *Sent) { r.Where = "../x" },
		"match":         func(r *Sent) { r.Match = -1 },
		"no key":        func(r *Sent) { r.Key = "" },
		"long key":      func(r *Sent) { r.Key = strings.Repeat("k", MaxKey+1) },
	} {
		r := sent("k")
		f(&r)
		if _, err := s.Add(1, r); !errors.Is(err, ErrBad) {
			t.Errorf("%s: %v", name, err)
		}
	}
	// as long as the page lets them be, in its own count
	r := sent("full")
	r.What, r.Before = strings.Repeat("\U0001F41B", MostWhat/2), strings.Repeat("ä", MostBefore)
	if _, err := s.Add(9, r); err != nil {
		t.Errorf("full: %v", err)
	}
	for i := 0; i < MaxPerUser; i++ {
		if _, err := s.Add(1, sent(fmt.Sprint(i))); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := s.Add(1, sent("more")); !errors.Is(err, ErrBusy) {
		t.Errorf("one more of a player: %v", err)
	}
	if n, err := s.Add(1, sent("0")); err != nil || n != 2 {
		t.Errorf("one sent again at the limit: %d, %v", n, err)
	}
	for u := int64(100); ; u++ {
		if _, err := s.Add(u, sent("x")); err != nil {
			if !errors.Is(err, ErrBusy) || u != 100+MaxPerHour-MaxPerUser-1 {
				t.Errorf("player %d: %v", u, err)
			}
			break
		}
	}
	*now = now.Add(time.Hour)
	if _, err := s.Add(1, sent("more")); err != nil {
		t.Errorf("an hour later: %v", err)
	}
}

type fakeUI []string

func (f *fakeUI) Send(user int64, event string, data any) bool {
	b, _ := json.Marshal(data)
	*f = append(*f, fmt.Sprintf("%d %s %s", user, event, b))
	return true
}

func TestServe(t *testing.T) {
	s, _ := testStore(t)
	var ui fakeUI
	good := json.RawMessage(`{"what":"The ring stayed blue.","before":"","where":"menus","match":0,"key":"k1"}`)
	if err := s.Serve(&ui, 5, good); err != nil {
		t.Error(err)
	}
	if err := s.Serve(&ui, 5, json.RawMessage(`{"what":"no","where":"menus","key":"k2"}`)); err == nil {
		t.Error("a bad report isn't logged")
	}
	if err := s.Serve(&ui, 5, json.RawMessage(`[1]`)); err == nil {
		t.Error("no report isn't logged")
	}
	(*Store)(nil).Serve(&ui, 5, good)
	for i := 1; i < MaxPerUser; i++ {
		s.Serve(&fakeUI{}, 5, json.RawMessage(fmt.Sprintf(`{"what":"The ring stayed blue.","where":"menus","key":"m%d"}`, i)))
	}
	s.Serve(&ui, 5, json.RawMessage(`{"what":"The ring stayed blue.","where":"menus","key":"k3"}`))
	want := fakeUI{`5 bug.sent {"key":"k1","number":1}`, `5 bug.failed {"key":"k2","why":"bad"}`, `5 bug.failed {"key":"","why":"bad"}`,
		`5 bug.failed {"key":"k1","why":"off"}`, `5 bug.failed {"key":"k3","why":"busy"}`}
	if !reflect.DeepEqual(ui, want) {
		t.Errorf("answers\n%s\nwant\n%s", strings.Join(ui, "\n"), strings.Join(want, "\n"))
	}
}
