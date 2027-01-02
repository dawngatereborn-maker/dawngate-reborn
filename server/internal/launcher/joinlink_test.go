package launcher

import (
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/blaze"
	"dawngate/server/internal/discord"
	"dawngate/server/internal/fire"
	"dawngate/server/internal/golden"
	"dawngate/server/internal/setup"
	"dawngate/server/internal/tdf"
	"dawngate/server/internal/tunnel"
)

func TestJoinLink(t *testing.T) {
	const code = "AbCdEfGhIjKlMnOpQrSt_-"
	for _, ok := range []string{"dawngatereborn://join/" + code, "DawngateReborn://JOIN/" + code + "/"} {
		if c, err := parseJoinLink(ok); err != nil || c != code || !IsJoinLink(ok) {
			t.Errorf("%q: %q %v", ok, c, err)
		}
	}
	for _, bad := range []string{"", "dawngatereborn:", "dawngatereborn://join/", "dawngatereborn://join/short",
		"dawngatereborn://join/" + code + "?x=1", "dawngatereborn://join/" + code + `" --server evil`,
		"dawngatereborn://join/../../" + code, "dawngatereborn://play/" + code, "https://join/" + code, "--server", "dawngatereborn"} {
		if c, err := parseJoinLink(bad); err == nil {
			t.Errorf("%q gave %q", bad, c)
		}
	}
	// the hand-over: taken once; the newest wins; an old one, a wrong one and a big one are thrown away
	dir, now := t.TempDir(), time.Now()
	l := setup.Layout{Root: filepath.Join(dir, DefaultFolder)}
	if err := LeaveJoinLink(dir, "dawngatereborn://join/"+strings.Repeat("a", 22), now); err != nil {
		t.Fatal(err)
	}
	if err := LeaveJoinLink(dir, "dawngatereborn://join/"+code, now); err != nil {
		t.Fatal(err)
	}
	if c, at := takeJoinLink(l, now.Add(time.Minute)); c != code || at.Sub(now).Abs() > 2*time.Second {
		t.Errorf("took %q %v", c, at)
	}
	if c, _ := takeJoinLink(l, now); c != "" {
		t.Errorf("took it twice: %q", c)
	}
	if err := LeaveJoinLink(dir, "dawngatereborn://join/x", now); err == nil {
		t.Error("a bad link left")
	}
	LeaveJoinLink(dir, "dawngatereborn://join/"+code, now)
	if c, _ := takeJoinLink(l, now.Add(joinPendingTTL+time.Minute)); c != "" {
		t.Error("an old link taken")
	}
	os.WriteFile(filepath.Join(l.Root, joinLinkFile), []byte(strings.Repeat("a", 1000)), 0o600)
	if c, _ := takeJoinLink(l, now); c != "" {
		t.Error("a big file taken")
	}
	if es, _ := os.ReadDir(l.Root); len(es) != 0 {
		t.Errorf("left behind: %v", es)
	}
}

func TestRegisterJoinLink(t *testing.T) {
	reg := &memRegistry{}
	exe := `C:\Games\Dawngate Reborn\Dawngate Reborn.exe`
	reg1 := func() bool {
		ch, err := registerScheme(reg, discordClassesRoot, JoinLinkScheme, "URL:Dawngate Reborn", exe, `"`+exe+`" "%1"`)
		if err != nil {
			t.Fatal(err)
		}
		return ch
	}
	if !reg1() || reg1() {
		t.Error("written wrongly")
	}
	if v, _ := reg.Get(`Software\Classes\dawngatereborn\shell\open\command`, ""); v != `"`+exe+`" "%1"` {
		t.Errorf("command %q", v)
	}
	if _, ok := reg.Get(`Software\Classes\dawngatereborn`, "URL Protocol"); !ok {
		t.Error("no URL Protocol")
	}
}

// The whole way with a real server and two fronts: A opens a public custom game, the server posts it with a Join
// button, the button's code is left as the page's link would, before B logs in, and B's game gets A's invite.
func TestFrontJoinLink(t *testing.T) {
	if testing.Short() {
		t.Skip("binds 127.0.9.80-82's ports")
	}
	delay := blaze.LobbyPostDelay
	blaze.LobbyPostDelay = time.Second
	t.Cleanup(func() { blaze.LobbyPostDelay = delay })
	posts := make(chan string, 8)
	hook := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		posts <- r.URL.RawQuery + "\n" + string(b)
		io.WriteString(w, `{"id":"1"}`)
	}))
	t.Cleanup(hook.Close)
	port, serverLog := serveTunnelLogged(t, joinServerAddr, "--test-discord-local", "--discord-webhook-lobby", hook.URL+"/api/webhooks/1/token",
		"--discord-lobby-join", "https://example.org/reborn-api", "--reborn-api-port", "42931")
	joinFront(t, joinFrontA, Bookmark{Address: joinServerAddr, GatewayPort: port})
	fb, lb, logB, _ := joinFront(t, joinFrontB, Bookmark{Address: joinServerAddr, GatewayPort: port})
	in := func(ip, mail string) *joinGame {
		g := newJoinGame(t, ip)
		if rep := g.call(1, 0x28, loginBody(mail+"#a")); rep.Error != FrontErrNewKey {
			t.Fatalf("%s's first login: %#x", mail, rep.Error)
		}
		g.login(mail + "#a")
		return g
	}
	ga := in(joinFrontA, "alpha")
	var create []byte
	for _, c := range golden.Load(t).Decode {
		if c.Name == "resetdedicatedserver_custom_request" {
			create = golden.Bytes(t, c.Hex)
		}
	}
	if rep := ga.call(blaze.ComponentGameManager, blaze.CmdGameManagerResetDedicatedServer, create); rep.Type != fire.Reply {
		t.Fatalf("createGame: %#x", rep.Error)
	}
	var body string
	select {
	case body = <-posts:
	case <-time.After(15 * time.Second):
		t.Fatalf("no post\n%s", readLogs(t, serverLog))
	}
	_, code, ok := strings.Cut(body, "https://example.org/reborn-api/join/")
	code, _, _ = strings.Cut(code, `"`)
	if !ok || !validJoinCode(code) || strings.Contains(body, joinServerAddr) || !strings.Contains(body, "with_components=true") ||
		!strings.Contains(body, " opened a custom game") || !strings.Contains(body, "image/jpeg") {
		t.Fatalf("the post: %.1500q", body)
	}
	resp, err := http.Get("http://" + joinServerAddr + ":42931/join/" + code + ".json")
	if err != nil {
		t.Fatal(err)
	}
	page, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if !strings.Contains(string(page), `"state":"open"`) || !strings.Contains(string(page), `"players":1,`) {
		t.Errorf("the page's lobby: %s", page)
	}
	if err := leaveJoinCode(lb, code, time.Now()); err != nil {
		t.Fatal(err)
	}
	gb := in(joinFrontB, "bravo")
	gb.call(blaze.ComponentUserSessions, blaze.CmdUserSessionsSetUserInfoAttribute,
		tdf.NewWriter().Int("ATTV", int64(blaze.UserInfoNewsSeen)).Int("MASK", 0).Bytes())
	gb.wait("the custom game's invite", func(fire.Frame) bool {
		return strings.Contains(strings.Join(gb.messages(), "\n"), "type 0x8FBFA37C")
	})
	waitLog(t, logB, "a Join from a lobby post's link", 0)
	// a code nobody knows: a line in the chat
	fb.join.mu.Lock()
	fb.join.pending = nil
	fb.join.mu.Unlock()
	leaveJoinCode(lb, strings.Repeat("z", 22), time.Now())
	gb.wait("the 'doesn't exist' line", func(fire.Frame) bool {
		return strings.Contains(strings.Join(gb.messages(), "\n"), "doesn't exist any more")
	})
}

// The launcher's window registers both links itself, so they work after an update before the first Play; not with Join
// off. The program running from its .old name during an update registers the real one.
func TestRegisterLinksAtLauncherStart(t *testing.T) {
	orig := discordRegistry
	t.Cleanup(func() { discordRegistry = orig })
	dir := t.TempDir()
	for ini, want := range map[string]bool{"": true, "discord_join = off\n": false, "discord = off\n": false} {
		reg := &memRegistry{}
		discordRegistry = reg
		os.WriteFile(filepath.Join(dir, ClientConfigName), []byte(ini), 0o600)
		RegisterLinks(dir)
		links := 0
		for k := range reg.v {
			if strings.Contains(k, `\shell\open\command`) {
				links++
			}
		}
		if (links == 2) != want || !want && links != 0 {
			t.Errorf("%q: %d links: %v", ini, links, reg.v)
		}
	}
	for in, want := range map[string]string{`C:\G\Dawngate Reborn.old.exe`: `C:\G\Dawngate Reborn.exe`, `C:\G\Dawngate Reborn.exe`: `C:\G\Dawngate Reborn.exe`} {
		if got := realProgram(in); got != want {
			t.Errorf("%s: %s", in, got)
		}
	}
}

// Discord starts the launcher for a Join and hands the secret over at once: the window keeps it for the game.
func TestListenForJoin(t *testing.T) {
	orig := listenDial
	t.Cleanup(func() { listenDial = orig })
	secret := joinSecret{Address: "play.example.org", Port: tunnel.DefaultPort, Code: strings.Repeat("c", 22)}.String()
	listenDial = func([]string) discord.Dialer {
		return func() (discord.Conn, string, error) {
			c, app := net.Pipe()
			go func() { // Discord: READY, the subscription's answer, then a broken Join and a good one
				buf := make([]byte, 4096)
				app.Read(buf)
				discord.WriteFrame(app, discord.OpFrame, map[string]any{"cmd": "DISPATCH", "evt": "READY"})
				app.Read(buf)
				discord.WriteFrame(app, discord.OpFrame, map[string]any{"cmd": "SUBSCRIBE", "nonce": "1"})
				for _, s := range []string{"dg1/nonsense", secret} {
					discord.WriteFrame(app, discord.OpFrame, map[string]any{"cmd": "DISPATCH", "evt": "ACTIVITY_JOIN", "data": map[string]any{"secret": s}})
				}
				io.Copy(io.Discard, app)
			}()
			return c, "test", nil
		}
	}
	dir := t.TempDir()
	joined := make(chan bool, 4)
	stop := ListenForJoin(dir, t.Logf, func() { joined <- true })
	if stop == nil {
		t.Fatal("not listening")
	}
	select {
	case <-joined:
	case <-time.After(10 * time.Second):
		t.Fatal("no Join")
	}
	stop()
	if got, _ := takeJoinLink(setup.Layout{Root: filepath.Join(dir, DefaultFolder)}, time.Now()); got != secret || len(joined) != 0 {
		t.Errorf("kept %q, %d more", got, len(joined))
	}
	os.WriteFile(filepath.Join(dir, ClientConfigName), []byte("discord_join = off\n"), 0o600)
	if ListenForJoin(dir, t.Logf, func() {}) != nil {
		t.Error("listens with Join off")
	}
	if _, err := parseJoinLink(JoinLinkScheme + "://join/" + secret); err == nil {
		t.Error("a web page's link can hand over a whole secret")
	}
}
