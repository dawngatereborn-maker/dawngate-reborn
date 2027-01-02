package discordhook

import (
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"
)

// A live message (the lobby card): built when it is sent, its edits upload the new picture and name every attachment
// and button, so none stays behind; with_components=true on each; refused with its button, it goes without.
func TestLiveMessage(t *testing.T) {
	rc := newReceiver(t)
	refuse := false
	rc.answer = func(n int, r request, w http.ResponseWriter) {
		if refuse && strings.Contains(r.Raw, `"style":5`) {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		io.WriteString(w, `{"id":"77"}`)
	}
	h, _ := New(rc.url(), Options{AllowLocal: true, sleep: (&sleeps{}).sleep})
	card := func(name string, buttons ...Button) Message {
		m := Message{Live: true, Buttons: buttons}
		m.Build = func() Message {
			return Message{Live: true, Buttons: buttons, Embeds: []Embed{{Title: name, Image: &Image{URL: AttachmentURL(name)}}},
				Files: []File{{Name: name, ContentType: "image/jpeg", Data: []byte("jpeg")}}}
		}
		return m
	}
	join := Button{Label: "Join lobby", URL: "https://example.org/join/abc"}
	ref := h.Post(card("a.jpg", join))
	wait(t, ref)
	h.Edit(ref, card("b.jpg", join))
	wait(t, h.Post(Message{Content: "between"}))
	h.Edit(ref, Message{Live: true, Embeds: []Embed{{Title: "closed"}}})
	wait(t, h.Post(Message{Content: "between"}))
	refuse = true
	if id, err := wait(t, h.Post(card("c.jpg", join))); err != nil || id != "77" {
		t.Errorf("refused with its button: %q %v", id, err)
	}
	h.Close(time.Second)
	rs := rc.requests()
	if len(rs) != 7 {
		t.Fatalf("%d requests", len(rs))
	}
	row := `"components":[{"type":1,"components":[{"type":2,"style":5,"label":"Join lobby","url":"https://example.org/join/abc"}]}]`
	for i, want := range map[int][]string{
		0: {row, `"attachments":[{"id":0,"filename":"a.jpg"}]`, `"parse":[]`},
		1: {row, `"attachments":[{"id":0,"filename":"b.jpg"}]`, `name="files[0]"`},
		3: {`"components":[]`, `"attachments":[]`},
		5: {row}, 6: {`"components":[]`, `"filename":"c.jpg"`}} {
		for _, w := range want {
			if !strings.Contains(rs[i].Raw, w) {
				t.Errorf("request %d lacks %s: %s", i, w, rs[i].Raw)
			}
		}
		if !strings.Contains(rs[i].Query, "with_components=true") {
			t.Errorf("request %d: query %q", i, rs[i].Query)
		}
	}
	if rs[1].Method != http.MethodPatch || rs[2].Query != "wait=true" || strings.Contains(rs[2].Raw, "components") {
		t.Errorf("%+v %+v", rs[1].Method, rs[2])
	}
}

// Delete removes a message after its last edit; one already gone is fine, one without an id sends nothing.
func TestDelete(t *testing.T) {
	rc := newReceiver(t)
	rc.answer = func(n int, r request, w http.ResponseWriter) {
		if r.Method == http.MethodDelete {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		io.WriteString(w, `{"id":"77"}`)
	}
	h, _ := New(rc.url(), Options{AllowLocal: true, sleep: (&sleeps{}).sleep})
	ref := h.Post(Message{Content: "a"})
	h.Edit(ref, Message{Content: "b"})
	h.Delete(ref)
	h.Delete(nil)
	h.Close(time.Second)
	h.Delete(ref)
	rs := rc.requests()
	if len(rs) != 3 || rs[2].Method != http.MethodDelete || !strings.HasSuffix(rs[2].Path, "/messages/77") || rs[2].Raw != "" {
		t.Errorf("%+v", rs)
	}
}

func TestParseLobbyJoin(t *testing.T) {
	if v, err := ParseLobbyJoin(" https://example.org/reborn-api/ "); err != nil || v != "https://example.org/reborn-api" {
		t.Errorf("%q %v", v, err)
	}
	for _, bad := range []string{"http://example.org", "example.org", "https://", "https://u:p@example.org", "https://example.org/?a=b", "dawngatereborn://join"} {
		if _, err := ParseLobbyJoin(bad); err == nil {
			t.Error(errors.New(bad + " accepted"))
		}
	}
	if _, err := ParseLobbyStyle("image"); err == nil {
		t.Error("image accepted")
	}
}
