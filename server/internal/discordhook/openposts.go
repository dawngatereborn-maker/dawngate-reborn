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
// remove those a crash left behind: their lobby or queue is gone and a Join button dead. The hooks' senders keep it
// (Options.Open), each once Discord has answered: a message is in the file until Discord has its last edit or its
// removal. Only message ids and their events are kept, never the webhook. A crash between Discord taking a new message
// and its answer leaves that one message unknown. Safe for concurrent use; a nil *OpenPosts keeps nothing.
type OpenPosts struct {
	path string
	logf func(format string, a ...any)

	mu    sync.Mutex
	posts []openPost
}

// openPost is a live message: an event's messages can only be removed by its own webhook.
type openPost struct {
	ID    string `json:"id"`
	Event Event  `json:"event"`
}

// LoadOpenPosts reads the file path (absent: no open messages; unreadable: none, and a log line).
func LoadOpenPosts(path string, logf func(string, ...any)) *OpenPosts {
	o := &OpenPosts{path: path, logf: logf}
	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return o
	}
	var posts []openPost
	if err == nil {
		err = json.Unmarshal(b, &posts)
	}
	if err != nil {
		logf("discord: the list of open posts can't be read, a post the last run left may stay: %v", err)
		return o
	}
	for _, p := range posts { // an id becomes part of a request's path
		if p.ID != "" && isDigits(p.ID) {
			o.posts = append(o.posts, p)
		}
	}
	return o
}

// IDs are the ids of e's open messages, oldest first.
func (o *OpenPosts) IDs(e Event) (ids []string) {
	if o == nil {
		return nil
	}
	o.mu.Lock()
	defer o.mu.Unlock()
	for _, p := range o.posts {
		if p.Event == e {
			ids = append(ids, p.ID)
		}
	}
	return ids
}

// set notes that message id is an open one of e's ("": it isn't open any more), and writes the file when that is news.
func (o *OpenPosts) set(id string, e Event) {
	if o == nil || id == "" {
		return
	}
	o.mu.Lock()
	defer o.mu.Unlock()
	i := slices.IndexFunc(o.posts, func(p openPost) bool { return p.ID == id })
	switch open := e != ""; {
	case open == (i >= 0):
		return
	case open:
		o.posts = append(o.posts, openPost{id, e})
	default:
		o.posts = slices.Delete(o.posts, i, i+1)
	}
	if err := o.write(); err != nil {
		o.logf("discord: the list of open posts can't be written: %v", err)
	}
}

// write replaces the file with a new one that is on the disk first, so a crash or a power cut leaves no half file.
func (o *OpenPosts) write() error {
	b, err := json.Marshal(o.posts)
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
