package blaze

import (
	"fmt"
	"strings"

	"dawngate/server/internal/discordhook"
)

// The lobby post's card style: an embed with who opened the lobby, the open seats and how long it has been open, and a
// picture of both teams the server draws (internal/scoreboard's Lobby). While they choose their Shapers it says only
// that; once the match runs it shows who plays which Shaper and counts the match's time. At its end it shows the full
// result (scoreboard's Result: every seat with its Shaper, numbers and items). The times are Discord's own relative
// timestamps: they count by themselves.
//
// Without a renderer, or when drawing fails, the teams are two fields of names. The picture is drawn when the message is
// sent (discordhook.Message.Build), so no lobby waits for it.

// LobbyCards are the card style's parts.
type LobbyCards struct {
	Draw func(LobbyPicture) ([]byte, error) // a JPEG; nil: no picture
	// Result draws the finished match (a JPEG); nil: Draw's teams with their scores stay
	Result func(ResultImage) ([]byte, error)
	Join   string // the join page's address (discordhook.Settings.LobbyJoin); "": no button
	Logf   func(format string, args ...any)
}

type lobbyCards struct {
	LobbyCards
	code func(gid int64) string          // publicJoinCode
	face func(id int64) (Portrait, bool) // PortraitOf
}

// LobbyPicture is what the picture shows.
type LobbyPicture struct {
	Title   string // "Decade's lobby"
	Line    string // "The Dawngate · 9 of 10 players"
	TeamCap int
	Teams   [2][]LobbyFace
	Winner  int    // 1 or 2 after the match
	Empty   string // what a seat without a player is: "Open seat", "Bot"
	Counts  bool   // the teams' "4/5"
}

// LobbyFace is a player on the picture and the join page. Sub is the line under the name (the Shaper, "Choosing"),
// Class the Shaper's PlayerClass, whose portrait takes the player icon's place, Score "9/4/14".
type LobbyFace struct {
	Name              string
	Host              bool
	Sub, Class, Score string
	Portrait
}

// The card's colours: open, running, closed.
const (
	lobbyGold  = 0xFFB61A
	lobbyGreen = 0x3FBF6B
	lobbyGray  = 0x5C5E66
)

// teamColors are the teams' colours in the pictures.
var teamColors = [2]int{0x54A6EC, 0xE5483F}

// TeamNames are the teams as the lobby calls them.
var TeamNames = [2]string{"Mortal Team", "Spirit Team"}

// joinURL is the join page for code.
func (c *lobbyCards) joinURL(code string) string { return c.Join + "/join/" + code }

func (d *DiscordLobbies) cardLocked(gid int64, p *lobbyPost, v LobbyView) (discordhook.Message, string) {
	c := d.card
	if !v.Open && p.last.Host != 0 { // the match keeps the name it opened with, whoever leaves
		v.Host, v.HostName = p.last.Host, p.last.HostName
		for t := range v.Teams {
			for i := range v.Teams[t] {
				v.Teams[t][i].Host = v.Teams[t][i].ID == v.Host
			}
		}
	}
	if v.Open || v.Picking || v.Started {
		p.last = v
	}
	host := func(v LobbyView) string {
		if d.names && v.HostName != "" {
			return v.HostName
		}
		return ""
	}
	e := discordhook.Embed{Footer: &discordhook.Footer{Text: "Unofficial, made by fans"}}
	m := discordhook.Message{Live: true}
	if !v.Over.Done || p.tidy { // a closed one too: it is removed later
		m.Open = discordhook.Lobby
	}
	picture := true
	switch {
	case v.Over.Done:
		e.Title, e.Color, e.Description = "Match ended without a result", lobbyGray, "The match stopped before a team won"
		if w := v.Over.Winner; w == 1 || w == 2 {
			var parts []string
			if v.Over.Length > 0 {
				parts = append(parts, "Game time **"+clock(v.Over.Length)+"**")
			}
			e.Title, e.Color, e.Description = TeamNames[w-1]+" won", teamColors[w-1], strings.Join(append(parts, "ended "+discordhook.Timestamp(v.Over.At, "R")), " · ")
		}
	case v.Picking:
		e.Title, e.Color, e.Description = "Match starting", lobbyGreen, "Players are choosing their Shapers"
	case v.Started:
		e.Title, e.Color, e.Description = "Match running", lobbyGreen, "Started "+discordhook.Timestamp(v.StartedAt, "R")
	case v.Open:
		who := "A player"
		if n := host(v); n != "" {
			who = discordhook.Escape(n)
		}
		e.Title, e.Color = who+" opened a custom game", lobbyGold
		e.Description = lobbySeats(v)
		if v.Region != "" {
			e.Description += " · " + discordhook.Escape(v.Region)
		}
		e.Description += " · opened " + discordhook.Timestamp(p.openedAt, "R")
		if v.BotsFill && v.Players < v.Capacity {
			e.Description += "\nBots fill the open seats"
		}
		if v.Players < v.Capacity {
			code := ""
			if c.Join != "" {
				code = c.code(gid)
			}
			if code != "" {
				m.Buttons = []discordhook.Button{{Label: "Join lobby", URL: c.joinURL(code)}}
			} else {
				e.Description += "\nJoin it from the custom games list in the game"
			}
		}
	default: // closed before a match, or private for now
		e.Title, e.Color, picture = "Custom game closed", lobbyGray, false
		if n := host(p.last); n != "" {
			e.Description = "Hosted by **" + discordhook.Escape(n) + "**"
		}
	}
	key := fmt.Sprintf("%q %q %+v %+v", e.Title, e.Description, m.Buttons, v.Teams)
	if !picture {
		m.Embeds = []discordhook.Embed{e}
		return m, key
	}
	p.sent++
	name, names := fmt.Sprintf("lobby-%d-%d.jpg", gid, p.sent), d.names
	base := m
	m.Build = func() discordhook.Message {
		out, e := base, e
		img, err := c.draw(v, names)
		if err == nil {
			e.Image = &discordhook.Image{URL: discordhook.AttachmentURL(name)}
			out.Files = []discordhook.File{{Name: name, ContentType: "image/jpeg", Data: img}}
		} else {
			c.logf("discord lobby post for game %d: no picture, the names as text (%v)", gid, err)
			e.Fields = lobbyFields(v, names)
		}
		out.Embeds = []discordhook.Embed{e}
		return out
	}
	return m, key
}

func (c *lobbyCards) logf(format string, args ...any) {
	if c.Logf != nil {
		c.Logf(format, args...)
	}
}

// lobbySeats says how many seats are free, and in which team when only one has any.
func lobbySeats(v LobbyView) string {
	left, s := v.Capacity-v.Players, "The lobby is full"
	switch {
	case left == 1:
		s = "**1 seat left**"
	case left > 1:
		s = fmt.Sprintf("**%d open seats**", left)
	default:
		return s
	}
	for t := range v.Teams {
		if len(v.Teams[t]) < v.TeamCap && len(v.Teams[1-t]) >= v.TeamCap {
			s += " in the " + TeamNames[t]
		}
	}
	return s
}

// draw is v's picture; a renderer's panic is an error.
func (c *lobbyCards) draw(v LobbyView, names bool) (img []byte, err error) {
	if c.Draw == nil {
		return nil, fmt.Errorf("no renderer")
	}
	if res := v.Over.Result; res != nil && c.Result != nil {
		img, err := drawResult(c.Result, res.shown(names))
		if err == nil {
			return img, nil
		}
		c.logf("discord lobby post: no full result, the teams instead (%v)", err)
	}
	defer func() {
		if p := recover(); p != nil {
			img, err = nil, fmt.Errorf("the renderer failed: %v", p)
		}
	}()
	return c.Draw(c.picture(v, names))
}

func (c *lobbyCards) picture(v LobbyView, names bool) LobbyPicture {
	p := LobbyPicture{Title: "Custom game", TeamCap: v.TeamCap, Winner: v.Over.Winner, Teams: c.faces(v, names),
		Empty: "Open seat", Counts: v.Over.Winner == 0}
	match := v.Started || v.Picking
	if names && v.HostName != "" {
		p.Title = v.HostName + "'s lobby"
		if match {
			p.Title = v.HostName + "'s match"
		}
	}
	if match {
		p.Empty = "Empty seat"
		if v.Bots > 0 {
			p.Empty = "Bot"
		}
	}
	line := []string{v.Map}
	who := fmt.Sprintf("%d of %d players", v.Players, v.Capacity)
	switch w := v.Over.Winner; {
	case w == 1 || w == 2:
		who = TeamNames[w-1] + " won"
		if v.Over.Length > 0 {
			who += " in " + clock(v.Over.Length)
		}
	case v.Over.Done:
		who = "Ended without a result"
	case v.Picking:
		who = "Choosing Shapers"
	default:
		if v.Pick != "" {
			line = append(line, v.Pick)
		}
		if v.Started {
			who = plural(v.Players, "player")
			if v.Bots > 0 {
				who += " and " + plural(v.Bots, "bot")
			}
		}
	}
	p.Line = strings.Join(append(line, who), " · ")
	return p
}

// faces are v's players; without names each is "Player", without its portrait.
func (c *lobbyCards) faces(v LobbyView, names bool) (out [2][]LobbyFace) {
	for t, seats := range v.Teams {
		for _, s := range seats {
			f := LobbyFace{Name: "Player", Host: s.Host, Sub: s.Shaper, Class: s.Portrait, Score: s.Score}
			if v.Picking {
				f.Sub = "Choosing"
			}
			if names {
				f.Name = s.Name
				if c.face != nil {
					f.Portrait, _ = c.face(s.ID)
				}
			}
			out[t] = append(out[t], f)
		}
	}
	return out
}

// lobbyFields are the teams as two columns of names.
func lobbyFields(v LobbyView, names bool) []discordhook.Field {
	var out []discordhook.Field
	for t, seats := range v.Teams {
		var lines []string
		for _, s := range seats {
			n := "Player"
			if names {
				n = discordhook.Escape(s.Name)
			}
			if s.Host {
				n += " (host)"
			}
			if s.Shaper != "" {
				n += ", " + discordhook.Escape(s.Shaper)
			}
			if s.Score != "" {
				n += " " + s.Score
			}
			lines = append(lines, n)
		}
		if open := v.TeamCap - len(seats); open > 0 && v.Open {
			lines = append(lines, fmt.Sprintf("*%d open*", open))
		}
		out = append(out, discordhook.Field{Name: fmt.Sprintf("%s %d/%d", TeamNames[t], len(seats), v.TeamCap),
			Value: strings.Join(lines, "\n"), Inline: true})
	}
	return out
}

// SetDiscordLobbyCards makes the lobby messages cards; oneChannel: the results go to the same webhook. Called before
// SetDiscordLobbies.
func (s *Server) SetDiscordLobbyCards(d *DiscordLobbies, c LobbyCards, oneChannel bool) {
	if d == nil {
		return
	}
	if c.Logf == nil {
		c.Logf = func(f string, a ...any) { s.Log.Logf("blaze", "   "+f, a...) }
	}
	d.oneChannel = oneChannel
	d.card = &lobbyCards{LobbyCards: c, code: s.publicJoinCode, face: s.PortraitOf}
}

// JoinLobby is a lobby as its join page shows it. State: "open", "full", "started" or "closed".
type JoinLobby struct {
	State             string
	Title, Map        string
	Players, Capacity int
	TeamCap           int
	Teams             [2][]LobbyFace
}

// JoinLobby is the lobby a Join button's code stands for; a code that is no public lobby's (any more) gives "closed".
func (s *Server) JoinLobby(code string) JoinLobby {
	d := s.discordLobbies.Load()
	gid, ok := s.publicLobby(code)
	if !ok || d == nil || d.card == nil {
		return JoinLobby{State: "closed"}
	}
	hg := s.hosted.get(gid)
	if hg == nil {
		return JoinLobby{State: "closed"}
	}
	v := hg.lobbyView()
	p := d.card.picture(v, d.names)
	j := JoinLobby{State: "open", Title: p.Title, Map: v.Map, Players: v.Players, Capacity: v.Capacity, TeamCap: v.TeamCap, Teams: p.Teams}
	switch {
	case v.Over.Done:
		return JoinLobby{State: "closed"}
	case v.Private:
		return JoinLobby{State: "closed"}
	case v.Started, v.Picking:
		return JoinLobby{State: "started"}
	case !v.Open:
		return JoinLobby{State: "closed"}
	case v.Players >= v.Capacity:
		j.State = "full"
	}
	return j
}
