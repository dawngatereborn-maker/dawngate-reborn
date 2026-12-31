package web

import (
	"bytes"
	"io"
	"net"
	"net/netip"
	"strings"
	"testing"

	"dawngate/server/internal/logging"
	"dawngate/server/internal/tunnel"
)

type tunnelConn struct {
	net.Conn
	peer string
}

func (c tunnelConn) LocalAddr() net.Addr { return &tunnel.Addr{Peer: netip.MustParseAddr(c.peer)} }
func (c tunnelConn) RemoteAddr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 5}
}

// TestCrashReportPath: off it is a 404; on it hands over the whole body with the player's real address, for a POST only;
// the body never reaches the log.
func TestCrashReportPath(t *testing.T) {
	var log bytes.Buffer
	h := &HTTP{Log: logging.New(&log)}
	body := strings.Repeat("secret", 100000)
	ask := func(method string) string {
		a, b := net.Pipe()
		go h.ServeConn(tunnelConn{a, "203.0.113.7"})
		go io.WriteString(b, method+" "+CrashReportPath+" HTTP/1.1\r\nContent-Length: 600000\r\n\r\n"+body)
		out, _ := io.ReadAll(b)
		return string(out)
	}
	if r := ask("POST"); !strings.HasPrefix(r, "HTTP/1.1 404 ") {
		t.Errorf("off: %q", r)
	}
	var from, got string
	h.SetCrash(func(peer string, report []byte) int { from, got = peer, string(report); return 200 })
	if r := ask("PUT"); !strings.HasPrefix(r, "HTTP/1.1 405 ") || got != "" {
		t.Errorf("PUT: %q", r)
	}
	if r := ask("POST"); !strings.HasPrefix(r, "HTTP/1.1 200 ") || got != body || from != "203.0.113.7" {
		t.Errorf("on: %q, %d bytes from %s", r, len(got), from)
	}
	if strings.Contains(log.String(), "secret") {
		t.Error("the log holds the body")
	}
}
