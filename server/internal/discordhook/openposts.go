package discordhook

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"slices"
	"sync"
)

// OpenPosts remembers in a file which messages are still live in Discord (Message.Open), so that the next start can
// remove those a crash left behind: their lobby is gone and their Join button dead. The hooks' senders keep it
// (Options.Open), each once Discord has answered: a message is in the file until Discord has its last edit or its
// removal. Only message ids are kept, never the webhook. A crash between Discord taking a new message and its answer
// leaves that one message unknown. Safe for concurrent use; a nil *OpenPosts keeps nothing.
type OpenPosts struct {
	path string
	logf func(format string, a ...any)

	mu  sync.Mutex
	ids []string
}

// LoadOpenPosts reads the file path (absent: no open messages; unreadable: none, and a log line).
func LoadOpenPosts(path string, logf func(string, ...any)) *OpenPosts {
	o := &OpenPosts{path: path, logf: logf}
	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return o
	}
	var ids []string
	if err == nil {
		err = json.Unmarshal(b, &ids)
	}
	if err != nil {
		logf("discord: the list of open posts can't be read, a post the last run left may stay: %v", err)
		return o
	}
	for _, id := range ids { // an id becomes part of a request's path
		if id != "" && isDigits(id) {
			o.ids = append(o.ids, id)
		}
	}
	return o
}

// IDs are the open messages' ids, oldest first.
func (o *OpenPosts) IDs() []string {
	if o == nil {
		return nil
	}
	o.mu.Lock()
	defer o.mu.Unlock()
	return slices.Clone(o.ids)
}

// set notes that message id is open or not, and writes the file when that is news.
func (o *OpenPosts) set(id string, open bool) {
	if o == nil || id == "" {
		return
	}
	o.mu.Lock()
	defer o.mu.Unlock()
	i := slices.Index(o.ids, id)
	switch {
	case open == (i >= 0):
		return
	case open:
		o.ids = append(o.ids, id)
	default:
		o.ids = slices.Delete(o.ids, i, i+1)
	}
	if err := o.write(); err != nil {
		o.logf("discord: the list of open posts can't be written: %v", err)
	}
}

// write replaces the file with a new one that is on the disk first, so a crash or a power cut leaves no half file.
func (o *OpenPosts) write() error {
	b, err := json.Marshal(o.ids)
	if err != nil {
		return err
	}
	tmp := o.path + ".tmp"
	f, err := os.Create(tmp)
	if err != nil {
		return err
	}
	_, err = f.Write(append(b, '\n'))
	if err = errors.Join(err, f.Sync(), f.Close()); err != nil {
		return fmt.Errorf("%s: %w", tmp, err)
	}
	return os.Rename(tmp, o.path)
}
