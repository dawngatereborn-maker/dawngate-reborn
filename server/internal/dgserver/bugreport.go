package dgserver

import (
	"encoding/json"
	"fmt"
	"path/filepath"
	"strings"
	"time"

	"dawngate/server/internal/bugreport"
	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/uichannel"
	"dawngate/server/internal/version"
)

// BugFolder is where the players' bug reports are kept, in the data folder. Nothing serves this folder.
const BugFolder = "bug-reports"

// wireBugReports serves the client's Bug Report window on the UI channel. Without a data folder (data "") the window
// hears that nothing was kept. hook (nil: none) gets a forum thread per report. The log gets a report's number, never its text.
func wireBugReports(data string, ui *uichannel.Server, hook *discordhook.Hook, nameOf func(int64) string, log *logging.Log, now func() time.Time) {
	var st *bugreport.Store
	if data != "" {
		st = &bugreport.Store{Dir: filepath.Join(data, BugFolder), Version: version.String(), Now: now, NameOf: nameOf}
		st.Kept = func(r bugreport.Report) {
			log.Logf("bug", "report %d kept (%s)", r.Number, bugreport.Places[r.Where])
			hook.Post(bugMessage(r))
		}
	}
	ui.Handle("bug.report", func(user int64, args json.RawMessage) error { return st.Serve(ui, user, args) })
}

// bugMessage is a report as a thread of the team's forum.
func bugMessage(r bugreport.Report) discordhook.Message {
	// in code marks nothing a player typed is a link, a mention or formatting
	code := func(s string) string { return "```\n" + strings.ReplaceAll(s, "`", "'") + "\n```" }
	first, _, _ := strings.Cut(r.What, "\n")
	text := "**What went wrong**\n" + code(r.What)
	if r.Before != "" {
		text += "\n**Just before**\n" + code(r.Before)
	}
	match := "not sent along"
	if r.Match > 0 {
		match = fmt.Sprint(r.Match)
	}
	e := discordhook.Embed{Title: fmt.Sprintf("Bug report %d", r.Number), Color: 0xD2552B, Description: text,
		Fields: []discordhook.Field{
			{Name: "Player", Value: discordhook.Escape(r.Player), Inline: true},
			{Name: "Where", Value: bugreport.Places[r.Where], Inline: true},
			{Name: "Last match", Value: match, Inline: true},
			{Name: "Version", Value: r.Version, Inline: true},
		}, Timestamp: r.Time}
	return discordhook.Message{Thread: fmt.Sprintf("%d: %s", r.Number, first), Embeds: []discordhook.Embed{e}}
}
