package rebornapi

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"testing"

	"dawngate/server/internal/store"
)

func TestBridgeForOlderLaunchers(t *testing.T) {
	dir := t.TempDir()
	up := filepath.Join(dir, "updates")
	write := func(rel, text string) {
		t.Helper()
		p := filepath.Join(up, filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	const oldList, newList = `{"version":"v1.1.9","files":[],"n":"old"}`, `{"version":"v1.1.9","files":[],"n":"new"}`
	write("manifest.json", newList)
	write("manifest.json.sig", "bb\n")
	write("Dawngate Reborn.exe", "new launcher")
	write("same.txt", "same")

	st, err := store.Open(filepath.Join(dir, "data", store.FileName))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	srv, err := Start(Config{Bind: "127.0.0.1", UpdatesDir: up, DataDir: filepath.Join(dir, "data"), Version: "v1.1.9", Store: st})
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	get := func(ua, path string) (int, string, string) {
		t.Helper()
		req, _ := http.NewRequest("GET", "http://"+srv.Addr()+path, nil)
		req.Header.Set("User-Agent", ua)
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		b, _ := io.ReadAll(resp.Body)
		return resp.StatusCode, string(b), resp.Header.Get(ManifestSigHeader)
	}
	check := func(ua, list, sig, exe string) {
		t.Helper()
		if _, b, h := get(ua, "/api/manifest"); b != list || h != sig {
			t.Errorf("%s: list %s, signature %s", ua, b, h)
		}
		if _, b, _ := get(ua, "/api/manifest.sig"); b != sig+"\n" {
			t.Errorf("%s: manifest.sig %q", ua, b)
		}
		if _, b, _ := get(ua, "/files/Dawngate%20Reborn.exe"); b != exe {
			t.Errorf("%s: launcher %q", ua, b)
		}
		if _, b, _ := get(ua, "/files/same.txt"); b != "same" {
			t.Errorf("%s: a file only the current list has: %q", ua, b)
		}
		if code, _, _ := get(ua, "/files/.bridge/manifest.json"); code != http.StatusNotFound {
			t.Errorf("%s: the folder itself is served: %d", ua, code)
		}
	}

	check("Dawngate-Reborn/v1.1.8", newList, "bb", "new launcher") // no folder: the current list for all
	write(".bridge/manifest.json", oldList)
	check("Dawngate-Reborn/v1.1.8", newList, "bb", "new launcher") // a list without its signature doesn't count
	write(".bridge/manifest.json.sig", "aa\n")
	write(".bridge/Dawngate Reborn.exe", "bridge launcher")

	for _, ua := range []string{"Dawngate-Reborn/v1.1.8", "Dawngate-Reborn/v1.0.12", "Dawngate-Reborn/1.1.8"} {
		check(ua, oldList, "aa", "bridge launcher")
	}
	for _, ua := range []string{"Dawngate-Reborn/v1.1.9", "Dawngate-Reborn/v1.1.10", "Dawngate-Reborn/v1.2.0", "Dawngate-Reborn/dev",
		"Dawngate-Reborn/dev-0123456789", "DawngateRebornLauncher/1.0.0", "DawngateRebornLauncher/v1.1.8", "Mozilla/5.0", ""} {
		check(ua, newList, "bb", "new launcher")
	}
}
