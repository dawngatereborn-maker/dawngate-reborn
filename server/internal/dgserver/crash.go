package dgserver

import (
	"errors"
	"fmt"
	"net/http"
	"path/filepath"
	"strings"
	"time"

	"dawngate/server/internal/crashreport"
	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/logging"
)

// CrashFolder is where the crash reports players sent are kept, in the data folder. Nothing serves this folder.
const CrashFolder = "crash-reports"

// crashReports is web.HTTP's SetCrash: it keeps a report in the data folder and posts a line about it (hook nil: none).
func crashReports(data string, hook *discordhook.Hook, log *logging.Log, now func() time.Time) func(string, []byte) int {
	st := &crashreport.Store{Dir: filepath.Join(data, CrashFolder), Now: now}
	st.Kept = func(in crashreport.Info, file string) {
		log.Logf("crash", "report %s kept: %s, version %s", file, in.Where(), in.Version)
		hook.Post(crashMessage(in, file, now()))
	}
	return func(peer string, report []byte) int {
		_, err := st.Add(peer, report)
		if err == nil {
			return http.StatusOK
		}
		log.Logf("crash", "a report wasn't kept: %v", err)
		if errors.Is(err, crashreport.ErrBusy) {
			return http.StatusTooManyRequests
		}
		return http.StatusBadRequest
	}
}

// crashMessage is the post about a report. The report itself stays on the server.
func crashMessage(in crashreport.Info, file string, at time.Time) discordhook.Message {
	// in code marks nothing a player typed is a link, a mention or formatting
	or := func(s, none string) string {
		if s == "" {
			return none
		}
		return "`" + strings.ReplaceAll(s, "`", "'") + "`"
	}
	note := "The player left no note."
	if in.Note != "" {
		note = "```\n" + strings.ReplaceAll(in.Note, "`", "'") + "\n```"
	}
	e := discordhook.Embed{Title: "A player's game crashed", Color: 0xB04A3A, Description: note,
		Fields: []discordhook.Field{
			{Name: "Where", Value: or(in.Where(), "unknown")},
			{Name: "Game was in", Value: or(in.Props["State-Current"], "unknown"), Inline: true},
			{Name: "Played for", Value: or(in.Props["App Duration"], "unknown"), Inline: true},
			{Name: "Memory", Value: fmt.Sprintf("%d MB", in.MemoryKB/1024), Inline: true},
			{Name: "Windows", Value: or(in.OS, "unknown"), Inline: true},
			{Name: "Contact", Value: or(in.Contact, "none given"), Inline: true},
		}, Footer: &discordhook.Footer{Text: file}}
	e.At(at)
	return discordhook.Message{Embeds: []discordhook.Embed{e}}
}
