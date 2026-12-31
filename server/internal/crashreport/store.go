package crashreport

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

// Limits of the server's folder: reports are small, but anyone with a session can send one.
const (
	MaxFolder  = 100 << 20 // bytes in the folder
	MaxPerHour = 30        // of all players
	MaxPerPeer = 3         // of one address in an hour
)

// ErrBusy: a limit is reached; the report isn't kept.
var ErrBusy = errors.New("too many crash reports")

// Store keeps clean reports in a folder.
type Store struct {
	Dir string
	Now func() time.Time
	// Kept hears of each report kept (nil: nobody)
	Kept func(in Info, file string)

	mu   sync.Mutex
	came []arrival
}

type arrival struct {
	at   time.Time
	peer string
}

// Add checks a report from peer (an address without its port) and keeps it.
func (s *Store) Add(peer string, report []byte) (string, error) {
	in, err := Read(report)
	if err != nil {
		return "", err
	}
	file, err := s.write(peer, report)
	if err != nil {
		return "", err
	}
	if s.Kept != nil {
		s.Kept(in, file)
	}
	return file, nil
}

func (s *Store) write(peer string, report []byte) (string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.Now()
	recent, own := s.came[:0], 0
	for _, a := range s.came {
		if now.Sub(a.at) < time.Hour {
			recent = append(recent, a)
			if a.peer == peer {
				own++
			}
		}
	}
	s.came = recent
	if len(recent) >= MaxPerHour || own >= MaxPerPeer {
		return "", fmt.Errorf("%w in an hour", ErrBusy)
	}
	if err := os.MkdirAll(s.Dir, 0o700); err != nil {
		return "", err
	}
	es, err := os.ReadDir(s.Dir)
	if err != nil {
		return "", err
	}
	size := int64(len(report))
	for _, e := range es {
		if fi, err := e.Info(); err == nil && strings.HasPrefix(e.Name(), "crash-") {
			size += fi.Size()
		}
	}
	if size > MaxFolder {
		return "", fmt.Errorf("%w: the folder holds its %d MB; move old ones away", ErrBusy, MaxFolder>>20)
	}
	var r [4]byte
	rand.Read(r[:])
	name := FileName(now, hex.EncodeToString(r[:]))
	f, err := os.OpenFile(filepath.Join(s.Dir, name), os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return "", err
	}
	_, err = f.Write(report)
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		os.Remove(filepath.Join(s.Dir, name))
		return "", err
	}
	s.came = append(s.came, arrival{now, peer})
	return name, nil
}
