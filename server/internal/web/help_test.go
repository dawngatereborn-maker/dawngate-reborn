package web

import (
	"io/fs"
	"regexp"
	"strings"
	"testing"
)

// The Help page comes with its pictures, as built-in answers.
func TestHelpPageServed(t *testing.T) {
	for path, kind := range map[string]string{"help.html?embed=1": "text/html", "help-art/page.jpg": "image/jpeg", "help-art/gear.png": "image/png"} {
		resp, _ := roundTrip(t, &HTTP{}, "GET /"+webContentRoot+"/common/"+path+" HTTP/1.1\r\n\r\n")
		if !strings.HasPrefix(resp, "HTTP/1.1 200 OK\r\nContent-Type: "+kind) {
			t.Errorf("%s: %q", path, resp[:min(len(resp), 80)])
		}
	}
}

// What the client's web view (EAWebKit, 2014) can run: no newer syntax or layout, no SVG, no WebP, nothing loaded from
// another host. The only outside addresses are the ones of OUTSIDE, which open in the player's own browser.
func TestHelpPage(t *testing.T) {
	page := string(HelpPage())
	for _, s := range []string{"window.dgAsk", "window.dgShow", "openExternalBrowser"} {
		if !strings.Contains(page, s) {
			t.Errorf("the page lacks %q", s)
		}
	}
	for _, re := range []string{`=>`, `\blet\s`, `\bconst\s`, "`", `(?i)display:\s*(inline-)?(flex|grid)`, `(?i)<svg`, `\bfetch\(`,
		`Promise`, `http://`, `(?i)\.webp`, `(?i)<script[^>]+src`, `var\(--`, `innerHTML`, `\beval\(`, `font-weight:\s*bold`} {
		if m := regexp.MustCompile(re).FindString(page); m != "" {
			t.Errorf("the page has %q", m)
		}
	}
	for _, m := range regexp.MustCompile(`https://([^/"]+)`).FindAllStringSubmatch(page, -1) {
		if m[1] != "discord.gg" && m[1] != "www.youtube.com" {
			t.Errorf("the page names %s", m[0])
		}
	}
	// a picture named in full is there
	for _, m := range regexp.MustCompile(`"(?:help-art/)?([a-z][a-z0-9_]+\.(?:jpg|png))"`).FindAllStringSubmatch(page, -1) {
		if _, err := fs.Stat(homeFiles, "www/help-art/"+m[1]); err != nil {
			t.Errorf("the page's picture %s is missing", m[1])
		}
	}
}
