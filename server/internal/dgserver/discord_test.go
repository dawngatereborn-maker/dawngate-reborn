package dgserver

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/discordhook"
)

const hookToken = "tok3n-must-never-be-logged_0123456789abcdefghijklmnopqrstuvwxyz"

// The Discord flags: a webhook that isn't Discord's is refused at the start (exit 2), a local receiver only with the
// test aid; the error never shows the URL.
func TestDiscordFlagsChecked(t *testing.T) {
	for _, args := range [][]string{
		{"--discord-webhook=https://example.com/api/webhooks/1/" + hookToken},
		{"--discord-webhook-server=http://127.0.0.1:9/api/webhooks/1/" + hookToken},
		{"--discord-webhook-lobby=http://127.0.0.1:9/api/webhooks/1/" + hookToken},
		{"--discord-queue-ping=@everyone"},
		{"--discord-names=maybe"},
		{"--discord-result-modes=pvp,ranked"},
		{"--discord-result-style=gif"},
	} {
		if code := Run(append(args, "--print-ports"), Hooks{}); code != 2 {
			t.Errorf("%v: exit %d", args, code)
		}
	}
	if code := Run([]string{"--test-discord-local", "--discord-webhook-server=http://127.0.0.1:9/api/webhooks/1/" + hookToken,
		"--discord-result-modes=practice", "--discord-names=off", "--discord-result-style=Image", "--print-ports"}, Hooks{}); code != 0 {
		t.Errorf("a local receiver with --test-discord-local: exit %d", code)
	}
}

// The start-up line names each event's webhook by the last digits of its id, never its token.
func TestDiscordStartLine(t *testing.T) {
	s := discordhook.DefaultSettings()
	s.URLs = discordhook.URLs{Default: "http://127.0.0.1:9/api/webhooks/123456789/" + hookToken}
	s.AllowLocal = true
	in, err := start(config{bind: "127.0.0.1", certs: testCerts(t), logDir: t.TempDir(), discord: s})
	if err != nil {
		t.Fatal(err)
	}
	path := in.log.Path
	in.stop()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	log := string(b)
	if strings.Contains(log, hookToken) {
		t.Errorf("the webhook's token is in the log:\n%s", log)
	}
	if !strings.Contains(log, "discord webhooks: queue on (local test receiver 127.0.0.1:9, webhook id …6789), result on (") ||
		!strings.Contains(log, "server off, lobby off") || !strings.Contains(log, "results of pvp,custom as text") {
		t.Errorf("no start-up line:\n%s", log)
	}
}

// The start removes the lobby and queue posts a crash left open (discord-open-posts.json in the data folder), each by
// its own webhook.
func TestLeftLobbyPostsRun(t *testing.T) {
	fd := newFakeDiscord(t)
	lobby, queue, data := "/api/webhooks/111/"+hookToken, "/api/webhooks/222/"+hookToken, t.TempDir()
	left := filepath.Join(data, openPostsName)
	if err := os.WriteFile(left, []byte(`[{"id":"77","event":"lobby"},{"id":"78","event":"queue"}]`), 0o644); err != nil {
		t.Fatal(err)
	}
	stop, started, done := make(chan struct{}), make(chan Info, 1), make(chan int, 1)
	go func() {
		done <- Run([]string{"--bind", "127.0.9.74", "--certs", testCerts(t), "--log", t.TempDir(), "--data", data, "--broadcast-file", "",
			"--plain", "off", "--tunnel", "on", "--gateway-port", "0", "--test-discord-local", "--discord-webhook-lobby", fd.srv.URL + lobby,
			"--discord-webhook", fd.srv.URL + queue},
			Hooks{Stop: stop, Quiet: true, Started: func(i Info) { started <- i }, StartFailed: func(error) { started <- Info{} }})
	}()
	if info := <-started; info.Log == "" {
		t.Fatal("dgserver didn't start")
	}
	for range 2 {
		select {
		case <-fd.got:
		case <-time.After(10 * time.Second):
			t.Error("not both removed")
		}
	}
	close(stop)
	<-done
	for _, p := range []string{lobby + "/messages/77", queue + "/messages/78"} {
		if got := fd.list(p); len(got) != 1 || got[0] != "DELETE " {
			t.Errorf("%s got %q", p[len(p)-2:], got)
		}
	}
	if b, _ := os.ReadFile(left); strings.TrimSpace(string(b)) != "[]" {
		t.Errorf("the file has %s", b)
	}
}
