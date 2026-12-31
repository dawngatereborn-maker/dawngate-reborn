package gmshost

import (
	"errors"
	"strings"
	"testing"
	"time"
)

// A region whose machine is still starting (wake.go): na1 isn't registered when the game is wanted.

func wakeStart(t *testing.T, f *fixture, id int64) (*Match, *recorder) {
	t.Helper()
	rec := newRecorder()
	begin := time.Now()
	mt, err := f.m.StartIn(custom(id), rec.Events(), Want{Region: "na"})
	if err != nil {
		t.Fatal(err)
	}
	if d := time.Since(begin); d > 200*time.Millisecond {
		t.Errorf("StartIn held its caller for %v", d)
	}
	return mt, rec
}

func homeFree(f *fixture) int { return f.m.sites[0].pool.Free() }

func TestWakeMachineComes(t *testing.T) {
	f := newRegionFixture(t, 0, nil)
	f.m.SetRegionWake(10 * time.Second)
	mt, rec := wakeStart(t, f, 1)
	if homeFree(f) != 1 {
		t.Errorf("%d ports free at home while waiting, want 1", homeFree(f))
	}
	time.Sleep(100 * time.Millisecond)
	na := &FakeLauncher{Run: playUntilKilled}
	f.m.AddTestMachine("na1", na, NewPool(21042, 21042), "203.0.113.7")
	waitReady(t, rec)
	wantPlacement(t, mt, "na1", "na", "na", "")
	if len(na.Envs()) != 1 || homeFree(f) != 2 {
		t.Errorf("na1 launched %d hosts, %d ports free at home; want 1 and 2", len(na.Envs()), homeFree(f))
	}
	mt.Abort("test over")
	if o := rec.wait(t); !o.Ready || o.Retries != 0 {
		t.Errorf("outcome %+v", o)
	}
}

// Nobody comes: at home after the limit, and the next game doesn't wait again, until a machine was seen.
func TestWakeNobodyComes(t *testing.T) {
	f := newRegionFixture(t, 0, nil)
	f.m.SetRegionWake(300 * time.Millisecond)
	mt, rec := wakeStart(t, f, 1)
	waitReady(t, rec)
	wantPlacement(t, mt, LocalSite, "eu", "na", FellBackDown)
	if log := f.log.String(); !strings.Contains(log, "game 1: wanted na, runs on local (eu): down (after 0.") {
		t.Errorf("log lacks the fallback:\n%s", log)
	}
	mt2, rec2 := wakeStart(t, f, 2)
	waitReady(t, rec2)
	wantPlacement(t, mt2, LocalSite, "eu", "na", FellBackDown)
	if strings.Contains(f.log.String(), "game 2 waits") {
		t.Error("game 2 waited for a region that just didn't come up")
	}
	for _, x := range []*Match{mt, mt2} {
		x.Abort("test over")
	}
	rec.wait(t)
	rec2.wait(t)
	if homeFree(f) != 2 {
		t.Errorf("%d ports free at home at the end", homeFree(f))
	}
}

// The game is ended while it waits: no host starts and its port comes back.
func TestWakeAbort(t *testing.T) {
	f := newRegionFixture(t, 0, nil)
	f.m.SetRegionWake(10 * time.Second)
	mt, rec := wakeStart(t, f, 1)
	mt.Abort("the player left")
	if o := rec.wait(t); o.Ready || o.Retries != 0 || !strings.Contains(o.Reason, "the player left") {
		t.Errorf("outcome %+v", o)
	}
	if homeFree(f) != 2 || strings.Contains(f.log.String(), "started pid") {
		t.Errorf("%d ports free at home; log:\n%s", homeFree(f), f.log.String())
	}
}

// The machine comes but its host doesn't start, or dies before gameReady: the game runs at home and says failed.
func TestWakeHostFails(t *testing.T) {
	for name, na := range map[string]*FakeLauncher{
		"launch": {Err: errors.New("hostFailed: no host copy")},
		"dies":   {Run: func(env Env, p *FakeProcess) { p.Exit(1) }},
	} {
		t.Run(name, func(t *testing.T) {
			f := newRegionFixture(t, 0, nil)
			f.m.SetRegionWake(10 * time.Second)
			mt, rec := wakeStart(t, f, 1)
			pool := NewPool(21042, 21042)
			f.m.AddTestMachine("na1", na, pool, "")
			waitReady(t, rec)
			wantPlacement(t, mt, LocalSite, "eu", "na", FellBackFailed)
			mt.Abort("test over")
			rec.wait(t)
			if pool.Free() != 1 || homeFree(f) != 2 {
				t.Errorf("free: %d on na1, %d at home", pool.Free(), homeFree(f))
			}
		})
	}
}

// The roster changes while the game waits: the host gets the newest one.
func TestWakeRosterChange(t *testing.T) {
	f := newRegionFixture(t, 0, nil)
	f.m.SetRegionWake(10 * time.Second)
	mt, rec := wakeStart(t, f, 1)
	ros := append([]RosterEntry(nil), custom(1).Roster...)
	ros[0].Name = "Newest"
	mt.UpdateRoster(ros)
	time.Sleep(50 * time.Millisecond)
	got := make(chan string, 1)
	f.m.AddTestMachine("na1", &FakeLauncher{Run: func(env Env, p *FakeProcess) {
		PlayHost(env, p, func(h *HostConn, cg CreateGame) error {
			got <- cg.Roster[0].Name
			<-p.Done()
			return nil
		})
	}}, NewPool(21042, 21042), "")
	waitReady(t, rec)
	if n := <-got; n != "Newest" {
		t.Errorf("the host's roster starts with %q", n)
	}
	mt.Abort("test over")
	rec.wait(t)
}

// The machine comes late and its host dies after RetryWindow, counted from the start of the wait: the wait gives the retry
// a third more time, so the game still runs at home; past that it ends, because the client no longer waits.
func TestWakeLateHostDies(t *testing.T) {
	for name, c := range map[string]struct {
		life    time.Duration
		retries int
	}{"in time": {time.Second, 1}, "too late": {2500 * time.Millisecond, 0}} {
		t.Run(name, func(t *testing.T) {
			f := newFixture(t, 2, playUntilKilled, func(c *Config) {
				c.RetryWindow = 1500 * time.Millisecond // up to 2 s with the wait
				c.HelloTimeout = 10 * time.Second
			})
			f.m.SetRegions("EU", map[string]string{"na1": "na"})
			f.m.SetRegionWake(10 * time.Second)
			mt, rec := wakeStart(t, f, 1)
			time.Sleep(700 * time.Millisecond)
			f.m.AddTestMachine("na1", &FakeLauncher{Run: func(env Env, p *FakeProcess) { time.Sleep(c.life); p.Exit(1) }},
				NewPool(21042, 21042), "")
			if c.retries > 0 {
				waitReady(t, rec)
				wantPlacement(t, mt, LocalSite, "eu", "na", FellBackFailed)
				mt.Abort("test over")
			}
			if o := rec.wait(t); o.Retries != c.retries {
				t.Errorf("outcome %+v, want %d retries", o, c.retries)
			}
		})
	}
}
