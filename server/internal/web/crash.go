package web

import (
	"fmt"
	"net"
	"net/http"

	"dawngate/server/internal/tunnel"
)

// CrashReportPath takes the crash reports players chose to send: a POST of crashreport's clean ZIP, made by Start-Client
// (the game's own form goes to /crash/ on the player's PC and never leaves it).
const CrashReportPath = "/dawngate/crashreport"

// SetCrash sets what keeps a crash report (without it: 404): peer is the sender's address without its port, the result
// the HTTP status. It may be set while the server runs. A report is never written to the log.
func (h *HTTP) SetCrash(keep func(peer string, report []byte) int) { h.crash.Store(&keep) }

// senderIP is the player's real address: through the tunnel RemoteAddr is one of the player's own PC, the same for all.
func senderIP(c net.Conn) string {
	if a := tunnel.Local(c); a != nil {
		return a.Peer.String()
	}
	return tunnel.PeerOf(c.RemoteAddr()).String()
}

func (h *HTTP) serveCrash(c net.Conn, peer, method string, report []byte) {
	status := http.StatusNotFound
	keep := h.crash.Load()
	switch {
	case keep == nil:
	case method != http.MethodPost:
		status = http.StatusMethodNotAllowed
	default:
		status = (*keep)(senderIP(c), report)
	}
	fmt.Fprintf(c, "HTTP/1.1 %d %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", status, http.StatusText(status))
	h.Log.Logf("http", "%s %s %s, %d bytes -> %d", peer, method, CrashReportPath, len(report), status)
}
