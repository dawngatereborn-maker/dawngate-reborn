package rebornapi

import (
	_ "embed"
	"net/http"
	"regexp"
	"strconv"
	"strings"
)

// The join page of the Discord lobby post's Join button: /join/<code> shows the lobby and opens the player's launcher
// with dawngatereborn://join/<code> (launcher/joinlink.go); /join/<code>.json is what it shows, asked again every few
// seconds; /join/icon/<id>.png a player's icon. It uses the website's own fonts and pictures (/assets), and works
// without them. The code is the only thing in the link.

// Join is the page's side of the server.
type Join struct {
	Lobby func(code string) JoinLobby // a code it doesn't know: State "closed"
	Icon  func(id uint32) []byte      // a PNG, nil for none
}

// JoinLobby is the page's JSON. State: open, full, started or closed (the last two without players).
type JoinLobby struct {
	State    string      `json:"state"`
	Title    string      `json:"title,omitempty"`
	Map      string      `json:"map,omitempty"`
	Players  int         `json:"players"`
	Capacity int         `json:"capacity"`
	TeamCap  int         `json:"teamCap"`
	Teams    [2]JoinTeam `json:"teams"`
}

type JoinTeam struct {
	Name    string       `json:"name"`
	Players []JoinPlayer `json:"players"`
}

type JoinPlayer struct {
	Name string `json:"name"`
	Host bool   `json:"host,omitempty"`
	Icon string `json:"icon,omitempty"` // the id for /join/icon/<id>.png
}

//go:embed join.html
var joinHTML []byte

// joinAsks is how often an address may ask for a lobby in a minute (an open page asks 12 times).
const joinAsks = 120

var joinCode = regexp.MustCompile(`^[A-Za-z0-9_-]{16,64}$`)

func (s *Server) handleJoin(w http.ResponseWriter, r *http.Request) {
	h := w.Header()
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Referrer-Policy", "no-referrer")
	h.Set("X-Robots-Tag", "noindex")
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	rest := strings.TrimPrefix(r.URL.Path, "/join/")
	if id, ok := strings.CutPrefix(rest, "icon/"); ok {
		n, err := strconv.ParseUint(strings.TrimSuffix(id, ".png"), 16, 32)
		b := []byte(nil)
		if err == nil {
			b = s.cfg.Join.Icon(uint32(n))
		}
		if b == nil {
			http.NotFound(w, r)
			return
		}
		h.Set("Content-Type", "image/png")
		h.Set("Cache-Control", "public, max-age=86400")
		w.Write(b)
		return
	}
	code, asJSON := strings.CutSuffix(rest, ".json")
	if !joinCode.MatchString(code) {
		http.NotFound(w, r)
		return
	}
	if asJSON {
		if !s.allow("join "+clientIP(r), joinAsks) {
			writeErr(w, http.StatusTooManyRequests, "too many requests")
			return
		}
		writeJSON(w, http.StatusOK, s.cfg.Join.Lobby(code))
		return
	}
	h.Set("Content-Type", "text/html; charset=utf-8")
	h.Set("Cache-Control", "no-store")
	h.Set("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src 'self'; font-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
	w.Write(joinHTML)
}
