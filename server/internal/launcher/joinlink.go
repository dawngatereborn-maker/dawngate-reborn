package launcher

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"dawngate/server/internal/discord"
	"dawngate/server/internal/setup"
)

// The Join button of a server's Discord lobby post (blaze/discordlobbycard.go) opens the server's join page
// (rebornapi/join.go), and the page opens dawngatereborn://join/<code>: this program, registered for that scheme per
// user as for Discord's own Join (discord_launch.go; only with discord_join on). The link holds nothing but the
// lobby's code: no address, key or option, so any web page can open one, and the most it can do is what the button
// does: the server the player is logged in on shows the game's own invite, which the player answers.
//
// The program started for a link writes the code into a small file in the data folder and ends when the game runs;
// else it opens the launcher. The running front looks for the file every second and takes it (also one left up to
// joinPendingTTL before the game started), then goes on as for a Join from Discord (front_join.go).

// JoinLinkScheme is the links' scheme.
const JoinLinkScheme = "dawngatereborn"

// joinLinkFile is the hand-over file in the data folder.
const joinLinkFile = "join-link.txt"

// joinLinkEvery is how often the front looks for the file.
const joinLinkEvery = time.Second

// IsJoinLink says whether a program argument is a link of the scheme (whatever it holds).
func IsJoinLink(arg string) bool {
	return len(arg) > len(JoinLinkScheme) && strings.EqualFold(arg[:len(JoinLinkScheme)+1], JoinLinkScheme+":")
}

// parseJoinLink is the code in dawngatereborn://join/<code>.
func parseJoinLink(link string) (string, error) {
	if !IsJoinLink(link) {
		return "", errors.New("not a join link")
	}
	rest := link[len(JoinLinkScheme)+1:]
	if len(rest) < 7 || !strings.EqualFold(rest[:7], "//join/") {
		return "", errors.New("not a join link")
	}
	code := strings.TrimSuffix(rest[7:], "/")
	if !validJoinCode(code) {
		return "", errors.New("the join code")
	}
	return code, nil
}

// LeaveJoinLink leaves link's code for the game's front, in the data folder of the program in exeDir.
func LeaveJoinLink(exeDir, link string, now time.Time) error {
	code, err := parseJoinLink(link)
	if err != nil {
		return err
	}
	ccfg, _ := ReadConfig(filepath.Join(exeDir, ClientConfigName))
	scfg, _ := ReadConfig(filepath.Join(exeDir, ServerConfigName))
	return leaveJoinCode(setup.Layout{Root: Resolve(exeDir, clientFolder(ccfg, scfg))}, code, now)
}

// ListenForJoin takes Discord's Join while the launcher's window is open and the game doesn't run yet: Discord starts
// this program for a Join and holds it for 180 seconds only, and the game's own connection to Discord begins with the
// game, which is later than that when the player updates or doesn't press Play at once. The secret is left for the
// front like a link's code. onJoin runs after that. It returns the function that ends it (nil with Discord or Join off).
func ListenForJoin(exeDir string, logf func(string, ...any), onJoin func()) func() {
	ccfg, _ := ReadConfig(filepath.Join(exeDir, ClientConfigName))
	scfg, _ := ReadConfig(filepath.Join(exeDir, ServerConfigName))
	dc, err := discordSetting("", ccfg, false, discordEnv)
	if err != nil {
		return nil
	}
	if on, _, err := discordJoinSetting("", ccfg, dc); err != nil || !on {
		return nil
	}
	l := setup.Layout{Root: Resolve(exeDir, clientFolder(ccfg, scfg))}
	p := discord.New(discord.Options{AppID: dc.appID, Pid: os.Getpid(), Dial: listenDial(dc.pipes), Logf: logf,
		OnJoin: func(secret string) {
			if _, err := parseJoinSecret(secret); err != nil {
				logf("discord: a Join that can't be used: %v", err)
				return
			}
			if err := leaveJoinCode(l, secret, time.Now()); err != nil {
				logf("discord: the Join wasn't kept: %v", err)
				return
			}
			onJoin()
		}})
	return p.Close
}

// listenDial is discord.DialPipes (the tests replace it).
var listenDial = discord.DialPipes

// leaveJoinCode leaves a link's code, or a Discord join secret, for the front.
func leaveJoinCode(l setup.Layout, code string, now time.Time) error {
	if err := os.MkdirAll(l.Root, 0o755); err != nil {
		return err
	}
	p := filepath.Join(l.Root, joinLinkFile)
	tmp := fmt.Sprintf("%s.%d", p, os.Getpid())
	if err := os.WriteFile(tmp, []byte(code), 0o600); err != nil {
		return err
	}
	if err := os.Chtimes(tmp, now, now); err != nil {
		os.Remove(tmp)
		return err
	}
	if err := os.Rename(tmp, p); err != nil {
		os.Remove(tmp)
		return err
	}
	return nil
}

// takeJoinLink takes the code or join secret left in l, and when it was left ("": none, too old, or neither).
func takeJoinLink(l setup.Layout, now time.Time) (string, time.Time) {
	p := filepath.Join(l.Root, joinLinkFile)
	st, err := os.Lstat(p)
	if err != nil || !st.Mode().IsRegular() {
		return "", time.Time{}
	}
	var b []byte
	if st.Size() <= discord.MaxSecret {
		if b, err = os.ReadFile(p); err != nil {
			return "", time.Time{} // being replaced: the next look
		}
	}
	if os.Remove(p) != nil {
		return "", time.Time{}
	}
	code, age := string(b), now.Sub(st.ModTime())
	if _, err := parseJoinSecret(code); err != nil && !validJoinCode(code) {
		return "", time.Time{}
	}
	if age > joinPendingTTL || age < -time.Minute {
		return "", time.Time{}
	}
	return code, st.ModTime()
}

// joinLinkLoop takes the codes left for the front.
func (f *Front) joinLinkLoop() {
	defer f.wg.Done()
	tick := time.NewTicker(joinLinkEvery)
	defer tick.Stop()
	for {
		if code, at := takeJoinLink(f.Layout, f.Now()); code != "" && !validJoinCode(code) {
			f.discordJoinSecret(code, at)
		} else if code != "" {
			f.logf("discord join: a Join from a lobby post's link")
			f.join.mu.Lock()
			f.join.pending = &pendingJoin{s: joinSecret{Code: code}, link: true, at: at}
			f.join.mu.Unlock()
			f.wakeJoin()
		}
		select {
		case <-f.done:
			return
		case <-tick.C:
		}
	}
}

// registerJoinLink registers this program for the scheme (under the test hook: in its own key).
func registerJoinLink(o IO, dc discordConfig) {
	exe, err := linkProgram()
	var changed bool
	if err == nil {
		changed, err = registerScheme(discordRegistry, discordLaunchRoot(dc.hook), JoinLinkScheme, "URL:Dawngate Reborn", exe, `"`+exe+`" "%1"`)
	}
	switch {
	case err != nil:
		fmt.Fprintf(o.Out, "  discord  the Join button of lobby posts can't start this program: %v\n", err)
	case changed:
		fmt.Fprintf(o.Out, "  discord  registered for the Join button of lobby posts (%s://)\n", JoinLinkScheme)
	}
}
