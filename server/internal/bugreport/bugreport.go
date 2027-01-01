// Package bugreport keeps the bug reports players write in the client's Bug Report window (client_ui/bugreport): one
// numbered file each in a folder of the server's data, which nothing serves. A report holds what the player typed, so
// it is the team's to read and nobody else's.
//
// The window sends a report as the UI channel's call bug.report {what, before, where, match, key} and gets bug.sent {key,
// number} or bug.failed {key, why: "busy"|"bad"|"off"}. The channel names the player by their login. A report whose
// answer got lost comes again with the same key and gets the same number.
package bugreport

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf16"
)

// The texts' lengths as the page counts them (UTF-16 units; bug.html has the same numbers), and the folder's limits:
// anyone with a login can send.
const (
	LeastWhat  = 10
	MostWhat   = 1000
	MostBefore = 500
	MaxKey     = 32
	MaxPerHour = 60     // of all players
	MaxPerUser = 5      // of one in an hour
	MaxReports = 20_000 // files in the folder
)

// Places are the window's answers to "Where did it happen?", as the team reads them.
var Places = map[string]string{"match": "In a match", "menus": "In the menus", "launcher": "In the launcher", "else": "Somewhere else"}

// The reasons a report isn't kept.
var (
	ErrBusy = errors.New("too many bug reports")
	ErrBad  = errors.New("not a bug report")
)

// Report is one report, as its file holds it.
type Report struct {
	Number  int    `json:"number"`
	Time    string `json:"time"` // RFC 3339, UTC
	Player  string `json:"player"`
	User    int64  `json:"user"`
	Version string `json:"version"` // the server's and, by the login's check, the player's
	Where   string `json:"where"`   // a key of Places
	What    string `json:"what"`
	Before  string `json:"before,omitempty"`
	Match   int64  `json:"match,omitempty"` // the match history's id the player let go along; not checked
}

// Sent is what the window sends.
type Sent struct {
	What   string `json:"what"`
	Before string `json:"before"`
	Where  string `json:"where"`
	Match  int64  `json:"match"`
	Key    string `json:"key"`
}

// Store keeps reports in the folder Dir.
type Store struct {
	Dir     string
	Version string
	Now     func() time.Time
	NameOf  func(user int64) string
	// Kept hears of each report kept (nil: nobody)
	Kept func(Report)

	mu   sync.Mutex
	came []arrival // of the last hour
}

type arrival struct {
	at     time.Time
	user   int64
	key    string
	number int
}

var fileName = regexp.MustCompile(`^bug-(\d{1,9})\.json$`)

// FileName is the file of a report.
func FileName(number int) string { return fmt.Sprintf("bug-%05d.json", number) }

// Add checks and keeps a report of user, and returns its number.
func (s *Store) Add(user int64, in Sent) (int, error) {
	in.What, in.Before = clean(in.What), clean(in.Before)
	if n := units(in.What); n < LeastWhat || n > MostWhat || units(in.Before) > MostBefore || Places[in.Where] == "" ||
		in.Match < 0 || in.Key == "" || len(in.Key) > MaxKey {
		return 0, ErrBad
	}
	r, fresh, err := s.write(user, in)
	if err == nil && fresh && s.Kept != nil {
		s.Kept(r)
	}
	return r.Number, err
}

func (s *Store) write(user int64, in Sent) (Report, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.Now()
	recent, own := s.came[:0], 0
	for _, a := range s.came {
		if now.Sub(a.at) < time.Hour {
			recent = append(recent, a)
			if a.user == user {
				own++
				if a.key == in.Key {
					return Report{Number: a.number}, false, nil
				}
			}
		}
	}
	s.came = recent
	if len(recent) >= MaxPerHour || own >= MaxPerUser {
		return Report{}, false, fmt.Errorf("%w in an hour", ErrBusy)
	}
	if err := os.MkdirAll(s.Dir, 0o700); err != nil {
		return Report{}, false, err
	}
	last, count, err := s.last()
	if err != nil {
		return Report{}, false, err
	}
	if count >= MaxReports {
		return Report{}, false, fmt.Errorf("%w: the folder holds its %d; move old ones away, but keep the newest", ErrBusy, MaxReports)
	}
	r := Report{Number: last + 1, Time: now.UTC().Format(time.RFC3339), User: user, Version: s.Version, Where: in.Where,
		What: in.What, Before: in.Before, Match: in.Match}
	if s.NameOf != nil {
		r.Player = s.NameOf(user)
	}
	body, err := json.MarshalIndent(r, "", "  ")
	if err != nil {
		return Report{}, false, err
	}
	file := filepath.Join(s.Dir, FileName(r.Number))
	f, err := os.OpenFile(file, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return Report{}, false, err
	}
	_, err = f.Write(append(body, '\n'))
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		os.Remove(file)
		return Report{}, false, err
	}
	s.came = append(s.came, arrival{now, user, in.Key, r.Number})
	return r, true, nil
}

// last is the highest number in the folder, and how many reports it holds.
func (s *Store) last() (number, count int, err error) {
	es, err := os.ReadDir(s.Dir)
	for _, e := range es {
		if m := fileName.FindStringSubmatch(e.Name()); m != nil {
			n, _ := strconv.Atoi(m[1])
			number, count = max(number, n), count+1
		}
	}
	return number, count, err
}

// clean is a typed text without what nobody types: control and invisible format characters. Lines stay lines.
func clean(s string) string {
	s = strings.NewReplacer("\r\n", "\n", "\r", "\n", "\t", " ").Replace(s)
	return strings.TrimSpace(strings.Map(func(r rune) rune {
		if r != '\n' && (unicode.IsControl(r) || unicode.Is(unicode.Cf, r)) {
			return -1
		}
		return r
	}, s))
}

func units(s string) int { return len(utf16.Encode([]rune(s))) }

// UI is the part of the UI channel a Store uses (uichannel.Server).
type UI interface {
	Send(user int64, event string, data any) bool
}

// Serve answers one bug.report call. s nil: the server keeps none.
func (s *Store) Serve(ui UI, user int64, args json.RawMessage) error {
	var in Sent
	number, err := 0, ErrBad
	if json.Unmarshal(args, &in) == nil {
		if s == nil {
			ui.Send(user, "bug.failed", map[string]string{"key": short(in.Key), "why": "off"})
			return nil
		}
		number, err = s.Add(user, in)
	}
	if err == nil {
		ui.Send(user, "bug.sent", map[string]any{"key": in.Key, "number": number})
		return nil
	}
	why := "off"
	if errors.Is(err, ErrBusy) {
		why = "busy"
	} else if errors.Is(err, ErrBad) {
		why = "bad"
	}
	ui.Send(user, "bug.failed", map[string]string{"key": short(in.Key), "why": why})
	return err
}

func short(key string) string { return key[:min(len(key), MaxKey)] }
