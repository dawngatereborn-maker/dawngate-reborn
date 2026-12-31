package blaze

import (
	"encoding/json"
	"fmt"
	"maps"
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
	ts.s.FairTeams = true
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
	ts.s.FairTeams = true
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
	ts.s.FairWordFrom = 1 // the test aid
	hg.mu.Lock()
	hg.custom.balance.at = time.Time{}
	hg.mu.Unlock()
	u.call(CallLobbyBalance, "")
	u.nc.SetReadDeadline(time.Now().Add(2 * time.Second))
	if line, err := u.read(); err != nil || !strings.Contains(line, `"fair":"`) {
		t.Errorf("with FairWordFrom 1: %q %v", line, err)
	}
}

// The question about a player's experience and the host's corrections: who gets them, what they change, and that they
// reach nobody else.
func TestLobbyExperience(t *testing.T) {
	ts := newTCPServer(t, nil)
	ts.s.FairTeams = true
	addr := attachUI(t, ts)
	ts.s.balanceGap = 0
	g := golden.Load(t)
	join := golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))
	var cs []*tcpClient
	for i, n := range []string{"alpha", "bravo", "charlie", "delta", "echo"} {
		c := ts.client(n + "@example.com")
		cs = append(cs, c)
		switch i {
		case 0:
			wantReply(t, "create", c.gm(CmdGameManagerResetDedicatedServer, golden.Bytes(t, decodeCase(t, g, "resetdedicatedserver_custom_request"))))
			c.note(ComponentGameManager, NotifyGameSetupID)
		case 4:
			wantReply(t, n+" spectates", c.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_spectate_request"))))
		default:
			wantReply(t, n+" joins", c.gm(CmdGameManagerJoinGame, join))
		}
	}
	// alpha, the host, has enough rated games: never asked
	if _, err := ts.s.Store.Update(accountOf(t, ts.s, cs[0].id), func(a *store.Account) {
		a.History.Rating = store.Rating{Value: 1500, RD: 80, Vol: .06, Games: 20}
	}); err != nil {
		t.Fatal(err)
	}
	enter := func(c *tcpClient) (*uiClient, LobbyState) {
		t.Helper()
		u := uiConnect(t, addr, c)
		u.call(CallLobbyEnter, "")
		return u, u.fairState()
	}
	host, hs := enter(cs[0])
	bravo, bs := enter(cs[1])
	enter(cs[4])
	if !hs.Fair || !bs.Fair {
		t.Errorf("fair: host %v, bravo %v", hs.Fair, bs.Fair)
	}
	bravo.drain()
	host.drain()

	asked := func(u *uiClient) bool {
		t.Helper()
		var m struct{ Data WelcomeState }
		if err := json.Unmarshal([]byte(u.event(EventWelcomeState)), &m); err != nil {
			t.Fatal(err)
		}
		return m.Data.Ask
	}
	host.call(CallWelcomeAsk, "")
	if asked(host) {
		t.Error("asked a player with twenty rated games")
	}
	bravo.call(CallWelcomeAsk, "")
	if !asked(bravo) {
		t.Error("a new player isn't asked")
	}
	bravo.call(CallWelcomeAnswer, `{"moba":9,"dawngate":1}`)
	bravo.quiet()
	bravo.call(CallWelcomeAnswer, `{"moba":4,"dawngate":3}`)
	if asked(bravo) {
		t.Error("asked again after the answer")
	}
	bravo.call(CallWelcomeAnswer, `{"moba":1,"dawngate":1}`)
	bravo.quiet()
	host.quiet() // an answer is nobody else's to hear of
	if e, _ := ts.s.Store.Experience(cs[1].id); e.Moba != 4 || e.Dawngate != 3 {
		t.Errorf("kept %+v", e)
	}

	// put off: not now, not in the next lobby of the day, later again, and after three times never
	now := time.Now()
	for i := 1; i <= 3; i++ {
		if !ts.s.askExperience(cs[2].id, now) {
			t.Fatalf("not asked, put off %d times", i-1)
		}
		if err := ts.s.Store.PutOffExperience(cs[2].id, now); err != nil {
			t.Fatal(err)
		}
		if ts.s.askExperience(cs[2].id, now.Add(time.Hour)) {
			t.Error("asked again within the hour")
		}
		now = now.Add(askAgain + time.Minute)
	}
	if ts.s.askExperience(cs[2].id, now) {
		t.Error("asked after three times")
	}

	// the host's corrections: in the host's copy only, at most three steps, for no one but the host to make
	host.call(CallLobbyCorrect, fmt.Sprintf(`{"name":%q,"step":1}`, cs[3].name)) // not on the list
	host.quiet()
	ts.s.FairMarkers = []string{strings.ToUpper(cs[0].name), cs[1].name}
	fix := func(name string, step int) {
		host.call(CallLobbyCorrect, fmt.Sprintf(`{"name":%q,"step":%d}`, name, step))
	}
	fixOf := func(st LobbyState, name string) int {
		for _, p := range st.Players {
			if p.Name == name {
				return p.Fix
			}
		}
		return -99
	}
	for i := 1; i <= 4; i++ {
		fix(cs[3].name, 1)
		if got := fixOf(host.fairState(), cs[3].name); got != min(i, 3) {
			t.Errorf("after %d: %d", i, got)
		}
	}
	bravo.quiet()
	bravo.call(CallLobbyCorrect, fmt.Sprintf(`{"name":%q,"step":-1}`, cs[0].name))
	bravo.quiet()
	fix("nobody", 1)
	host.quiet()
	bravo.call(CallLobbySetReady, `{"ready":true}`)
	if st := bravo.fairState(); fixOf(st, cs[3].name) != 0 {
		t.Error("a player got the host's correction")
	}
	if st := host.fairState(); fixOf(st, cs[3].name) != 3 {
		t.Error("the host lost the correction")
	}

	// alpha 1500, bravo 1850 by the answer, charlie 1300, delta 1300+450: the two strong ones are apart
	host.call(CallLobbyBalance, "")
	var b struct{ Data LobbyBalanced }
	if err := json.Unmarshal([]byte(host.event(EventLobbyBalanced)), &b); err != nil {
		t.Fatal(err)
	}
	if side := b.Data.Teams[0]; slices.Contains(side, cs[1].name) == slices.Contains(side, cs[3].name) {
		t.Errorf("bravo and delta together: %v", b.Data.Teams)
	}

	// whose corrections count: the host's own here, a trusted player's in every lobby, nobody's who is on no list
	set := func(who, player int64, n int) {
		t.Helper()
		if err := ts.s.Store.SetCorrection(who, player, n); err != nil {
			t.Fatal(err)
		}
	}
	h, b2, c2, d2 := cs[0].id, cs[1].id, cs[2].id, cs[3].id
	set(b2, c2, 2)
	set(b2, d2, -1)
	set(c2, d2, -3)
	check := func(what string, host int64, want map[int64]int) {
		t.Helper()
		if got := ts.s.fairFixes(host); !maps.Equal(got, want) {
			t.Errorf("%s: %v, want %v", what, got, want)
		}
	}
	check("own only", h, map[int64]int{d2: 3})
	check("a host on no list", c2, map[int64]int{})
	ts.s.FairTrusted = []string{cs[1].name, "nobody by that name"}
	check("with a trusted player's", h, map[int64]int{c2: 2, d2: 2})
	check("a trusted player's in anyone's lobby", c2, map[int64]int{c2: 2, d2: -1})
	check("the trusted player hosts", b2, map[int64]int{c2: 2, d2: -1})
	ts.s.FairTrusted = []string{cs[1].name, cs[2].name}
	check("two trusted: their average", h, map[int64]int{c2: 2, d2: 1})
	host.drain()
	bravo.call(CallLobbySetReady, `{"ready":false}`)
	if st := host.fairState(); !st.Mark || fixOf(st, cs[2].name) != 0 {
		t.Errorf("the host's copy: mark %v, another's correction shown: %d", st.Mark, fixOf(st, cs[2].name))
	}
	ts.s.FairMarkers = nil
	bravo.call(CallLobbySetReady, `{"ready":true}`)
	if st := host.fairState(); st.Mark || fixOf(st, cs[3].name) != 0 {
		t.Error("taken off the list, but still marking")
	}

	ts.s.FairTeams = false // the switch: the client keeps its own button and nobody is asked
	host.drain()
	host.call(CallLobbyBalance, "")
	host.quiet()
	bravo.call(CallLobbySetReady, `{"ready":false}`)
	if st := host.fairState(); st.Fair || st.Mark || fixOf(st, cs[3].name) != 0 {
		t.Errorf("off, but %+v", st)
	}
}

// fairState is the next lobby.state.
func (u *uiClient) fairState() LobbyState {
	u.t.Helper()
	var m struct{ Data LobbyState }
	if err := json.Unmarshal([]byte(u.event(EventLobbyState)), &m); err != nil {
		u.t.Fatal(err)
	}
	return m.Data
}
