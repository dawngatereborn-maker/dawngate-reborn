package launcher

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"time"

	"dawngate/server/internal/crashreport"
	"dawngate/server/internal/web"
)

const (
	crashRead  = 60 * time.Second // for the game's form, all on this PC
	crashReply = 60 * time.Second // for the server's answer
)

// crashOwn is the HTTP status for a report that stays here: what the front has always answered, so CrashRpt treats it as
// before.
const crashOwn = http.StatusNotFound

// serveCrash takes the form of the game's crash window. The player pressed Send for it, so crashreport's clean part of it
// (no pictures, no settings, no names) goes to the server of the current session. Everything else stays on this PC. The
// window hears 200 only when the server has kept the report.
func (f *Front) serveCrash(c net.Conn, br *bufio.Reader) {
	c.SetDeadline(time.Now().Add(crashRead))
	req, err := http.ReadRequest(br)
	if err != nil {
		answerData(c, http.StatusBadRequest, "text/plain", nil, "")
		return
	}
	defer req.Body.Close()
	if req.Method != http.MethodPost {
		answerData(c, crashOwn, "text/plain", nil, "")
		return
	}
	if strings.EqualFold(req.Header.Get("Expect"), "100-continue") {
		io.WriteString(c, "HTTP/1.1 100 Continue\r\n\r\n")
	}
	report, in, err := crashreport.Clean(req.Header.Get("Content-Type"), req.Body)
	io.Copy(io.Discard, io.LimitReader(req.Body, crashreport.MaxForm)) // the sender reads the answer only after its body
	c.SetDeadline(time.Now().Add(crashReply + 10*time.Second))
	switch {
	case errors.Is(err, crashreport.ErrNotAsked):
		f.logf("an error report of the game stays on this PC (nobody asked the player)")
		answerData(c, crashOwn, "text/plain", nil, "")
		return
	case err != nil:
		f.logf("the game's crash report can't be read and stays on this PC: %v", err)
		answerData(c, crashOwn, "text/plain", nil, "")
		return
	}
	s := f.current()
	if s == nil {
		f.logf("the game's crash report (%s) stays on this PC: no server to send it to", in.Where())
		answerData(c, http.StatusServiceUnavailable, "text/plain", nil, "")
		return
	}
	status, err := f.sendCrash(s, c, report)
	if err != nil {
		f.logf("the game's crash report (%s) didn't reach %s: %v", in.Where(), s.b.Tag, err)
		status = http.StatusServiceUnavailable
	} else {
		f.logf("the game's crash report (%s, %d bytes, no pictures) sent to %s: %d", in.Where(), len(report), s.b.Tag, status)
	}
	answerData(c, status, "text/plain", []byte(http.StatusText(status)), "")
}

func (f *Front) sendCrash(s *frontSession, c net.Conn, report []byte) (int, error) {
	up, err := s.c.OpenStream(s.serverPort(f, f.Ports.HTTP), tcpAddr(c.RemoteAddr()))
	if err != nil {
		return 0, err
	}
	defer up.Close()
	if !f.track(up, true) {
		return 0, errClosedFront
	}
	defer f.track(up, false)
	up.SetDeadline(time.Now().Add(crashReply))
	head := fmt.Sprintf("POST %s HTTP/1.1\r\nHost: server\r\nContent-Type: application/zip\r\nContent-Length: %d\r\nConnection: close\r\n\r\n",
		web.CrashReportPath, len(report))
	if _, err := io.Copy(up, io.MultiReader(strings.NewReader(head), bytes.NewReader(report))); err != nil {
		return 0, err
	}
	resp, err := http.ReadResponse(bufio.NewReader(up), nil)
	if err != nil {
		return 0, err
	}
	resp.Body.Close()
	return resp.StatusCode, nil
}
