package dgserver

import (
	"flag"
	"fmt"
	"time"

	"dawngate/server/internal/discordhook"
)

// discordFlags are the --discord-... flags (the Discord channel posts by webhook; Start-Server.ini's discord_...
// keys). The webhook URLs are secrets: they are never logged (discordhook.Mask), and the flag listing (-h) shows
// only their empty defaults.
type discordFlags struct {
	s                                discordhook.Settings
	names, queueEdit, resultModes    *string
	resultStyle                      *string
	webhook, queue, result, srv, png *string
	lobby, lobbyStyle, lobbyJoin     *string
	crash                            *string
	bug                              *string
}

// addDiscordFlags declares the flags on fs.
func addDiscordFlags(fs *flag.FlagSet) *discordFlags {
	d := &discordFlags{s: discordhook.DefaultSettings()}
	d.webhook = fs.String("discord-webhook", "", "the Discord webhook (https://discord.com/api/webhooks/<id>/<token>; keep it secret) for the queue message and the match results, unless they have their own; empty = none")
	d.queue = fs.String("discord-webhook-queue", "", "the queue message's own Discord webhook (empty = --discord-webhook)")
	d.result = fs.String("discord-webhook-result", "", "the match results' own Discord webhook (empty = --discord-webhook)")
	d.srv = fs.String("discord-webhook-server", "", "the Discord webhook for the server's status (online, going down, back after a crash); only this one, never --discord-webhook; empty = none")
	d.lobby = fs.String("discord-webhook-lobby", "", "the Discord webhook for public custom games: one message per lobby, edited as players join, never a ping; only this one, never --discord-webhook; empty = none")
	d.lobbyStyle = fs.String("discord-lobby-style", "card", "how a public custom game is posted: card (a picture of both teams, the time it is open or running, the Join button) or text (one line)")
	d.lobbyJoin = fs.String("discord-lobby-join", "", "the card's Join button: this server's public https address up to its account API (--reborn-api-port), e.g. https://example.org/reborn-api; the button opens <address>/join/<code>; empty = no button")
	d.crash = fs.String("discord-webhook-crash", "", "the Discord webhook for a line per crash report a player sent (use a private channel: it holds what the player typed); only this one, never --discord-webhook; empty = none")
	d.bug = fs.String("discord-webhook-bug", "", "the webhook of a Discord forum that gets a thread per bug report a player sent (use a private forum: it holds what the player typed); only this one, never --discord-webhook; empty = none")
	d.png = fs.String("discord-queue-ping", "", "a Discord role id the queue message pings (empty = no ping)")
	fs.DurationVar(&d.s.PingCooldown, "discord-ping-cooldown", d.s.PingCooldown, "the queue message pings the role at most this often")
	fs.DurationVar(&d.s.PingMinWait, "discord-ping-min-wait", d.s.PingMinWait, "no ping when the match starts sooner than this anyway")
	d.names = fs.String("discord-names", "on", `Discord posts show player names: on, or off ("a player")`)
	d.queueEdit = fs.String("discord-queue-edit", "on", "the queue message: on = one message edited live, off = a new post per change")
	d.resultModes = fs.String("discord-result-modes", "pvp,custom", "the modes whose match results are posted, comma-separated: pvp, custom, practice (also a practice group's game); none")
	d.resultStyle = fs.String("discord-result-style", "text", "how a match result is posted: text (a row per player with the items) or image (a picture of the scoreboard drawn with the game's art beside the content file; posts the game's art to Discord)")
	fs.BoolVar(&d.s.AllowLocal, "test-discord-local", false, "test aid: also accept http://127.x.x.x:<port>/api/webhooks/<id>/<token> webhooks (a local fake receiver)")
	return d
}

// settings checks the flags (the error names the flag, never a URL).
func (d *discordFlags) settings() (discordhook.Settings, error) {
	s := d.s
	s.URLs = discordhook.URLs{Default: *d.webhook, Queue: *d.queue, Result: *d.result, Server: *d.srv, Lobby: *d.lobby, Crash: *d.crash, Bug: *d.bug}
	s.PingRole = *d.png
	var err error
	if s.Names, err = discordhook.ParseOnOff(*d.names); err != nil {
		return s, fmt.Errorf("--discord-names: %v", err)
	}
	if s.QueueEdit, err = discordhook.ParseOnOff(*d.queueEdit); err != nil {
		return s, fmt.Errorf("--discord-queue-edit: %v", err)
	}
	if s.ResultModes, err = discordhook.ParseModes(*d.resultModes); err != nil {
		return s, fmt.Errorf("--discord-result-modes: %v", err)
	}
	if s.ResultStyle, err = discordhook.ParseStyle(*d.resultStyle); err != nil {
		return s, fmt.Errorf("--discord-result-style: %v", err)
	}
	if s.LobbyStyle, err = discordhook.ParseLobbyStyle(*d.lobbyStyle); err != nil {
		return s, fmt.Errorf("--discord-lobby-style: %v", err)
	}
	if s.LobbyJoin, err = discordhook.ParseLobbyJoin(*d.lobbyJoin); err != nil {
		return s, fmt.Errorf("--discord-lobby-join: %v", err)
	}
	if err := s.Check(); err != nil {
		return s, fmt.Errorf("--%v", err)
	}
	return s, nil
}

// openPostsName is the file in the data folder that lists the lobby and queue posts still open in Discord (discordhook.OpenPosts).
const openPostsName = "discord-open-posts.json"

// discordFlush is how long a stop waits for the Discord posts still queued (the "going down" post).
const discordFlush = 3 * time.Second
