package web

import (
	"fmt"
	"io/fs"
	"regexp"
	"strings"
	"testing"

	"dawngate/server/internal/bugreport"
)

// The Help page and the Bug Report window come with their pictures, as built-in answers.
func TestHelpPageServed(t *testing.T) {
	for path, kind := range map[string]string{"help.html?embed=1": "text/html", "help-art/page.jpg": "image/jpeg", "bug.html?embed=1": "text/html", "help-art/gear.png": "image/png"} {
		resp, _ := roundTrip(t, &HTTP{}, "GET /"+webContentRoot+"/common/"+path+" HTTP/1.1\r\n\r\n")
		if !strings.HasPrefix(resp, "HTTP/1.1 200 OK\r\nContent-Type: "+kind) {
			t.Errorf("%s: %q", path, resp[:min(len(resp), 80)])
		}
	}
}

// What the client's web view (EAWebKit, 2014) can run: no newer syntax or layout, no SVG, no WebP, nothing loaded from
// another host. The only outside addresses are the ones of OUTSIDE, which open in the player's own browser.
func TestHelpPages(t *testing.T) {
	for name, p := range map[string]struct {
		page []byte
		has  []string
	}{
		"help.html": {HelpPage(), []string{"window.dgAsk", "window.dgShow", "openExternalBrowser", `lead("bug")`}},
		"bug.html": {BugPage(), []string{"window.dgAsk", "window.dgBug", "window.dgReport", "window.dgSent", "window.dgFailed",
			"games.json", fmt.Sprintf("LEAST = %d, WHAT = %d, BEFORE = %d;", bugreport.LeastWhat, bugreport.MostWhat, bugreport.MostBefore)}},
	} {
		checkPage(t, name, string(p.page), p.has)
	}
	for id := range bugreport.Places {
		if !strings.Contains(string(BugPage()), `["`+id+`", "`+bugreport.Places[id]+`"]`) {
			t.Errorf("bug.html lacks the place %q", id)
		}
	}
}

func checkPage(t *testing.T, name, page string, has []string) {
	t.Helper()
	for _, s := range has {
		if !strings.Contains(page, s) {
			t.Errorf("%s lacks %q", name, s)
		}
	}
	for _, re := range []string{`=>`, `\blet\s`, `\bconst\s`, "`", `(?i)display:\s*(inline-)?(flex|grid)`, `(?i)<svg`, `\bfetch\(`,
		`Promise`, `http://`, `(?i)\.webp`, `(?i)<script[^>]+src`, `var\(--`, `innerHTML`, `\beval\(`, `font-weight:\s*bold`} {
		if m := regexp.MustCompile(re).FindString(page); m != "" {
			t.Errorf("%s has %q", name, m)
		}
	}
	for _, m := range regexp.MustCompile(`https://([^/"]+)`).FindAllStringSubmatch(page, -1) {
		if m[1] != "discord.gg" && m[1] != "www.youtube.com" {
			t.Errorf("%s names %s", name, m[0])
		}
	}
	// a picture named in full is there
	for _, m := range regexp.MustCompile(`"(?:help-art/)?([a-z][a-z0-9_]+\.(?:jpg|png))"`).FindAllStringSubmatch(page, -1) {
		if _, err := fs.Stat(homeFiles, "www/help-art/"+m[1]); err != nil {
			t.Errorf("%s: the picture %s is missing", name, m[1])
		}
	}
}
