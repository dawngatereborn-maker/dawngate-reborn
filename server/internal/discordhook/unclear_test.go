package discordhook

import (
	"errors"
	"fmt"
	"net/http"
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
