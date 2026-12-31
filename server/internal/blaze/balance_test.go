package blaze

import (
	"encoding/json"
	"slices"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/golden"
	"dawngate/server/internal/store"
	"dawngate/server/internal/tdf"
)

// BALANCE2: the host's press answers with the teams, to the host alone; a guest's press and one while the roster is
// locked answer nothing; the next press has other teams as fair, and so on until all were offered; applied as the
// host's client applies a drag, the players are on the named teams.
func TestLobbyBalance(t *testing.T) {
	ts := newTCPServer(t, nil)
	addr := attachUI(t, ts)
	ts.s.balanceGap = 0
	g := golden.Load(t)
	var cs []*tcpClient
	values := []float64{1800, 1795, 1500, 1495, 1200, 1195}
	join := golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))
	for i, n := range []string{"alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf"} {
		c := ts.client(n + "@example.com")
		cs = append(cs, c)
		switch {
		case i == 0:
			wantReply(t, "create", c.gm(CmdGameManagerResetDedicatedServer, golden.Bytes(t, decodeCase(t, g, "resetdedicatedserver_custom_request"))))
			c.note(ComponentGameManager, NotifyGameSetupID)
		case i < 6:
			wantReply(t, n+" joins", c.gm(CmdGameManagerJoinGame, join))
		default:
			wantReply(t, n+" spectates", c.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_spectate_request"))))
		}
		if i < 6 {
			if _, err := ts.s.Store.Update(accountOf(t, ts.s, c.id), func(a *store.Account) {
				a.History.Rating = store.Rating{Value: values[i], RD: 80, Vol: .06, Games: 20}
			}); err != nil {
				t.Fatal(err)
			}
		}
	}
	host, guest := uiConnect(t, addr, cs[0]), uiConnect(t, addr, cs[1])

	press := func() LobbyBalanced {
		t.Helper()
		host.call(CallLobbyBalance, "")
		var got struct {
			Event string
			Data  LobbyBalanced
		}
		host.nc.SetReadDeadline(time.Now().Add(2 * time.Second))
		line, err := host.read()
		if err != nil || json.Unmarshal([]byte(line), &got) != nil || got.Event != EventLobbyBalanced {
			t.Fatalf("%q %v", line, err)
		}
		if strings.ContainsAny(line, "0123456789") {
			t.Errorf("a number in %s", line)
		}
		return got.Data
	}
	value := func(names []string) (sum float64) {
		for i, c := range cs[:6] {
			if slices.Contains(names, c.name) {
				sum += values[i]
			}
		}
		return
	}
	seen := map[string]bool{}
	first := press()
	for p, b := 0, first; p < 2; p, b = p+1, press() {
		if len(b.Teams[0]) != 3 || len(b.Teams[1]) != 3 || slices.Contains(append(b.Teams[0], b.Teams[1]...), cs[6].name) {
			t.Fatalf("teams %v", b.Teams)
		}
		if d := value(b.Teams[0]) - value(b.Teams[1]); d > 80 || d < -80 || b.Fair != "even" || !b.More {
			t.Errorf("press %d: %+v, apart %v", p, b, d)
		}
		side := b.Teams[0]
		if !slices.Contains(side, cs[0].name) {
			side = b.Teams[1]
		}
		slices.Sort(side)
		if k := strings.Join(side, " "); seen[k] {
			t.Errorf("press %d: the same teams again: %s", p, k)
		} else {
			seen[k] = true
		}
	}

	// the host's client moves them (as after a drag) and the next answer knows it
	var l []*tdf.Writer
	for team, names := range first.Teams {
		for _, c := range cs[:6] {
			if slices.Contains(names, c.name) {
				l = append(l, tdf.NewWriter().Int("PID", c.id).Int("TIDX", int64(team)))
			}
		}
	}
	wantReply(t, "swap", cs[0].gm(CmdGameManagerSwapPlayersTeam, tdf.NewWriter().Int("GID", 1).List("LGAM", tdf.TypeStruct, l).Bytes()))
	hg := ts.s.hosted.get(1)
	hg.mu.Lock()
	for _, hp := range hg.players[:6] {
		if !slices.Contains(first.Teams[hp.p.Team], hp.p.Name) {
			t.Errorf("%s on team %d", hp.p.Name, hp.p.Team)
		}
	}
	hg.mu.Unlock()

	guest.call(CallLobbyBalance, "")
	guest.quiet()
	lock := tdf.NewWriter().Map("ATTR", tdf.TypeString, tdf.TypeString, tdf.KV(AttrRosterLocked, "1")).Int("GID", 1)
	wantReply(t, "lock", cs[0].gm(CmdGameManagerSetGameAttributes, lock.Bytes()))
	host.call(CallLobbyBalance, "")
	host.quiet()
	hg.mu.Lock()
	hg.game.Attrs = mergeAttrs(hg.game.Attrs, []tdf.Pair{tdf.KV(AttrRosterLocked, "0")})
	hg.custom.balance.at = time.Now()
	hg.mu.Unlock()
	ts.s.balanceGap = time.Minute // two presses at once are one
	host.call(CallLobbyBalance, "")
	host.quiet()
}

// Two against one is about a person: no word.
func TestLobbyBalanceSmall(t *testing.T) {
	ts := newTCPServer(t, nil)
	addr := attachUI(t, ts)
	g := golden.Load(t)
	a, b := ts.client("alpha@example.com"), ts.client("bravo@example.com")
	wantReply(t, "create", a.gm(CmdGameManagerResetDedicatedServer, golden.Bytes(t, decodeCase(t, g, "resetdedicatedserver_custom_request"))))
	a.note(ComponentGameManager, NotifyGameSetupID)
	u := uiConnect(t, addr, a)
	u.call(CallLobbyBalance, "") // alone: nothing to split
	u.quiet()
	hg := ts.s.hosted.get(1)
	hg.mu.Lock()
	hg.custom.balance.at = time.Time{}
	hg.mu.Unlock()
	wantReply(t, "join", b.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))))
	u.call(CallLobbyBalance, "")
	u.nc.SetReadDeadline(time.Now().Add(2 * time.Second))
	line, err := u.read()
	if err != nil || strings.Contains(line, "fair") || !strings.Contains(line, a.name) || !strings.Contains(line, b.name) {
		t.Errorf("%q %v", line, err)
	}
}
