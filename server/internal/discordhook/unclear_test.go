package discordhook

import (
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

// A slow Discord takes the message and answers too late: the lobby must not be posted again, neither by a retry nor
// by the edits that follow. A connection that never stood is tried again as before.
func TestSlowAnswerPostsOnce(t *testing.T) {
	for _, tc := range []struct {
		name   string
		answer func(w http.ResponseWriter, r request)
	}{
		{"too late", func(w http.ResponseWriter, r request) {
			time.Sleep(150 * time.Millisecond)
			fmt.Fprint(w, `{"id":"1"}`)
		}},
		{"504", func(w http.ResponseWriter, r request) { w.WriteHeader(http.StatusGatewayTimeout) }},
		{"no id", func(w http.ResponseWriter, r request) { fmt.Fprint(w, `{`) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rc := newReceiver(t)
			rc.answer = func(n int, r request, w http.ResponseWriter) {
				if n == 1 {
					tc.answer(w, r)
					return
				}
				fmt.Fprintf(w, `{"id":"%d"}`, 1000+n)
			}
			h, err := New(rc.url(), Options{AllowLocal: true, Client: &http.Client{Timeout: 50 * time.Millisecond}, sleep: (&sleeps{}).sleep})
			if err != nil {
				t.Fatal(err)
			}
			ref := h.Post(Message{Content: "lobby"})
			if id, err := wait(t, ref); id != "" || (err != nil && !errors.Is(err, ErrUnclear)) {
				t.Fatalf("post: %q %v", id, err)
			}
			for i := 0; i < 3; i++ {
				h.Edit(ref, Message{Content: fmt.Sprint("edit ", i)})
			}
			h.Delete(ref)
			if id, err := wait(t, h.Post(Message{Content: "next lobby"})); id != "1002" || err != nil {
				t.Errorf("the next lobby: %q %v", id, err)
			}
			h.Close(time.Second)
			if n := len(rc.requests()); n != 2 {
				t.Errorf("%d requests, want one a lobby", n)
			}
		})
	}
}

// A connection that breaks while the picture is still going up: Discord can't have the message, so it is tried again.
func TestBrokenUploadIsSentAgain(t *testing.T) {
	var n atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if n.Add(1) == 1 {
			c, _, err := w.(http.Hijacker).Hijack()
			if err == nil {
				c.Close() // most of the body not read
			}
			return
		}
		io.Copy(io.Discard, r.Body)
		fmt.Fprint(w, `{"id":"7"}`)
	}))
	defer srv.Close()
	h, err := New(srv.URL+"/api/webhooks/1/token", Options{AllowLocal: true, sleep: (&sleeps{}).sleep})
	if err != nil {
		t.Fatal(err)
	}
	defer h.Close(time.Second)
	ref := h.Post(Message{Content: "lobby", Files: []File{{Name: "a.jpg", Data: make([]byte, 32<<20)}}})
	if id, err := wait(t, ref); id != "7" || err != nil || n.Load() != 2 {
		t.Errorf("%q %v after %d requests", id, err, n.Load())
	}
}
