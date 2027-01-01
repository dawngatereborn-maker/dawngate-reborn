package dgserver

import (
	"encoding/json"
	"path/filepath"
	"time"

	"dawngate/server/internal/bugreport"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/uichannel"
	"dawngate/server/internal/version"
)

// BugFolder is where the players' bug reports are kept, in the data folder. Nothing serves this folder.
const BugFolder = "bug-reports"

// wireBugReports serves the client's Bug Report window on the UI channel. Without a data folder (data "") the window
// hears that nothing was kept. The log gets a report's number, never its text.
func wireBugReports(data string, ui *uichannel.Server, nameOf func(int64) string, log *logging.Log, now func() time.Time) {
	var st *bugreport.Store
	if data != "" {
		st = &bugreport.Store{Dir: filepath.Join(data, BugFolder), Version: version.String(), Now: now, NameOf: nameOf}
		st.Kept = func(r bugreport.Report) {
			log.Logf("bug", "report %d kept (%s)", r.Number, bugreport.Places[r.Where])
		}
	}
	ui.Handle("bug.report", func(user int64, args json.RawMessage) error { return st.Serve(ui, user, args) })
}
