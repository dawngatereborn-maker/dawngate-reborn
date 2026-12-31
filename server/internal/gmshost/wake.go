package gmshost

import (
	"fmt"
	"net"
	"strconv"
	"sync"
	"time"
)

// A region's machine can be asleep: it is stopped while nobody is online and comes up again, about 30 s later, once
// somebody is. A game wanted there in between found no machine registered and ran at home, so the first match of the day
// was played on the wrong side of the ocean. With SetRegionWake such a game waits for the machine.
//
// The wait must not hold the player's request (the server answers a session's requests in turn), so StartIn returns the
// match at once, as for a started host: it has its place at home (a port, kept free for the fallback) and a waker instead
// of a host process. When a machine of the region registers, the match's goroutine starts the host there; when none does
// in time, or the start fails, it starts at home and says why (FellBack). A player who leaves meanwhile ends it (Abort).
//
// A region where nobody came up is not waited for again for WakeRetry, unless a game finds a machine there first: a region
// that is down for good costs one game the wait, not every game.

// DefaultRegionWake is dgserver's wait (--region-wake). The machine needs about 30 s; the client waits at least 90 s for
// NotifyGameSetup, and a host is ready 2 to 8 s after its start.
const DefaultRegionWake = 45 * time.Second

// WakeRetry is how long a region that didn't come up is taken as down without a wait.
const WakeRetry = 10 * time.Minute

// wakePoll is how often a waker looks for the region's machine.
const wakePoll = 250 * time.Millisecond

// SetRegionWake sets how long a game wanted in a region with no machine registered waits for one (0: it doesn't, the
// game runs at home at once).
func (m *Manager) SetRegionWake(d time.Duration) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.reg.wake = d
}

// waker stands in for the host process of a match that waits for its region.
type waker struct {
	stop chan struct{} // closed by Kill
	once sync.Once
	done chan struct{} // closed when the wait is over
}

func (w *waker) Pid() int { return 0 }

func (w *waker) Kill() error {
	w.once.Do(func() { close(w.stop) })
	return nil
}

func (w *waker) Wait() (int, error) {
	<-w.done
	return -1, nil
}

// wait looks for a machine of region until one registered, limit is over or the match was ended.
func (w *waker) wait(m *Manager, region, level string, limit time.Duration) {
	defer close(w.done)
	end := time.NewTimer(limit)
	defer end.Stop()
	tick := time.NewTicker(wakePoll)
	defer tick.Stop()
	for {
		select {
		case <-w.stop:
			return
		case <-end.C:
			return
		case <-tick.C:
			m.mu.Lock()
			_, why := m.awaySite(region, level)
			m.mu.Unlock()
			if why != FellBackDown {
				return // there is one, or a reason that waiting doesn't change
			}
		}
	}
}

// startWaking starts a match that waits for region's machine; nil when the game shall run at home at once (no wait set,
// the region didn't come up a short time ago, or no port at home to fall back to: Start says that error).
func (m *Manager) startWaking(game CreateGame, ev Events, region string) *Match {
	m.mu.Lock()
	limit := m.reg.wake
	if at, ok := m.reg.noWake[region]; limit <= 0 || m.closed || ok && time.Since(at) < WakeRetry {
		m.mu.Unlock()
		return nil
	}
	st, port, err := m.takePort(nil, m.reg.home)
	if err != nil {
		m.mu.Unlock()
		return nil
	}
	m.nextID++
	mt, _ := m.newMatch(m.nextID, st, port, game, ev, false)
	mt.Region, mt.Wanted = region, region
	w := &waker{stop: make(chan struct{}), done: make(chan struct{})}
	mt.proc, mt.waking, mt.wakeLimit = w, w, limit
	m.mu.Unlock()
	m.log.Logf(who, "match %d: game %d waits up to %v for a machine in region %s", mt.ID, game.GameID, limit, region)
	go w.wait(m, region, game.Level, limit)
	go mt.run()
	return mt
}

// afterWake starts the host of a match whose wait is over (on the match's goroutine): on a machine of its region, else at
// home on the port it kept. It reports whether a host was started.
func (m *Manager) afterWake(mt *Match) bool {
	mt.waking = nil
	waited := time.Since(mt.started).Seconds()
	region, gid := mt.Wanted, mt.Game.GameID
	m.mu.Lock()
	if m.closed {
		m.mu.Unlock()
		return false
	}
	home, homePort := mt.site, mt.Port
	pick, why := m.awaySite(region, mt.Game.Level)
	limit := m.reg.limit
	if limit <= 0 {
		limit = RegionLaunchTimeout
	}
	if pick != nil {
		delete(m.reg.noWake, region)
		st, port, err := m.takePort(pick, "")
		if err != nil {
			why = FellBackFull
		} else {
			env := m.moveTo(mt, st, port)
			m.mu.Unlock()
			p, err := launchFor(st.launcher, env, limit)
			m.mu.Lock()
			if err == nil {
				mt.proc = p
				bind := mt.Bind
				m.mu.Unlock()
				home.pool.Release(homePort)
				m.log.Logf(who, "match %d: started pid %d%s in region %s for game %d after %.1f s of waiting, GMS %s", mt.ID,
					p.Pid(), onSite(st), region, gid, waited, bind)
				return true
			}
			why = FellBackFailed
			st.pool.Release(port)
			m.log.Logf(who, "match %d (game %d): launch on %s in region %s failed: %v", mt.ID, gid, st.name, region, err)
		}
	} else if why == FellBackDown {
		if m.reg.noWake == nil {
			m.reg.noWake = map[string]time.Time{}
		}
		m.reg.noWake[region] = time.Now()
	}
	env := m.moveTo(mt, home, homePort)
	mt.Region, mt.FellBack = m.siteRegion(home), why
	m.mu.Unlock()
	p, err := home.launcher.Launch(env)
	if err != nil {
		m.log.Logf(who, "match %d (game %d): launch at home after the wait failed: %v", mt.ID, gid, err)
		return false
	}
	m.mu.Lock()
	mt.proc = p
	m.mu.Unlock()
	m.log.Logf(who, "game %d: wanted %s, runs on %s (%s): %s (after %.1f s of waiting)", gid, region, home.name, mt.Region,
		why, waited)
	return true
}

// moveTo gives mt its place on st with port and a new token (m.mu held), and returns its host's environment.
func (m *Manager) moveTo(mt *Match, st *site, port int) Env {
	mt.site, mt.Site, mt.GMSHost, mt.Port = st, st.name, st.gmsHost, port
	mt.Bind = net.JoinHostPort(st.bindHost, strconv.Itoa(port))
	mt.token, mt.helloSeen = newToken(), false
	return Env{Control: m.ln.Addr().String(), Match: mt.ID, Token: mt.token, Bind: mt.Bind}
}

// launchFor is l.Launch with a time limit: a launcher that doesn't answer within d counts as failed, and a process it
// starts later is killed.
func launchFor(l Launcher, env Env, d time.Duration) (Process, error) {
	type result struct {
		p   Process
		err error
	}
	ch := make(chan result, 1)
	go func() {
		p, err := l.Launch(env)
		ch <- result{p, err}
	}()
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case r := <-ch:
		return r.p, r.err
	case <-t.C:
		go func() {
			if late := <-ch; late.p != nil {
				late.p.Kill()
			}
		}()
		return nil, fmt.Errorf("no answer to launchHost within %v", d)
	}
}
