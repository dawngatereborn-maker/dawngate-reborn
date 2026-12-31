package launcher

import (
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"dawngate/server/internal/dgserver"
)

// Start-Server.ini's fair_teams key: in the template, off, and known, passed as --fair-teams, which dgserver accepts
// (and refuses a bad value); none from a file without it (dgserver's default, off).
func TestFairTeamsKey(t *testing.T) {
	cfg, _, err := LoadOrCreate(filepath.Join(t.TempDir(), ServerConfigName), ServerConfigText)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(serverKeys, "fair_teams") {
		t.Error("fair_teams isn't a known key")
	}
	if got := strings.Join(FairTeamsFlags(cfg), " "); got != "--fair-teams=off" {
		t.Errorf("the template's flag: %s", got)
	}
	lists := FairTeamsFlags(Config{"fair_teams": "on", "fair_teams_markers": "Ann, Bo", "fair_teams_trusted": "Cy"})
	if got := strings.Join(lists, " "); got != "--fair-teams=on --fair-teams-markers=Ann, Bo --fair-teams-trusted=Cy" {
		t.Errorf("the lists: %s", got)
	}
	if code := dgserver.Run(append(lists, "--print-ports"), dgserver.Hooks{}); code != 0 {
		t.Errorf("the lists: exit %d", code)
	}
	for v, want := range map[string]int{"off": 0, "on": 0, "maybe": 2} {
		if code := dgserver.Run(append(FairTeamsFlags(Config{"fair_teams": v}), "--print-ports"), dgserver.Hooks{}); code != want {
			t.Errorf("fair_teams = %s: exit %d", v, code)
		}
	}
	if f := FairTeamsFlags(Config{"address": "127.0.0.1"}); len(f) != 0 {
		t.Errorf("an older file: %v", f)
	}
}
