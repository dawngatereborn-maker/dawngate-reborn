package blaze

import (
	"fmt"
	"slices"
	"strings"
	"time"

	"dawngate/server/internal/discordhook"
)

// The result post's card style (discord_result_style card): a picture of the whole scoreboard in the lobby card's look
// (internal/scoreboard's Result) with the teams' names, posted without a notification. The lobby's own message shows
// the same picture at its match's end (DiscordLobbies.Ended). It leaves out the matches resultSkipped names. Nothing
// changes or removes a posted result.

// resultMinLength is the shortest match the card style posts [Brad's choice].
const resultMinLength = 5 * time.Minute

// resultSkipped says why the card style doesn't post a match ("" = it does).
func resultSkipped(r matchResult, private bool) string {
	switch {
	case private:
		return "a private lobby's"
	case len(r.Players) < 2:
		return "fewer than two players"
	case r.Duration < resultMinLength:
		return "under " + resultMinLength.String()
	}
	return ""
}

// teamWords puts the teams' names in place of "Team 1" and "Team 2".
var teamWords = strings.NewReplacer("Team 1", TeamNames[0], "Team 2", TeamNames[1])

// card is r as the picture shows it.
func (r matchResult) card() ResultImage {
	img := ResultImage{Title: "No winner", Rows: r.Rows}
	kills := r.Kills
	if !r.KillsKnown {
		for _, row := range r.Rows {
			kills[row.Team-1] += row.Kills
		}
	}
	first := 0
	if w := r.WinnerTeam; w == 1 || w == 2 {
		first = w - 1
		img.Winner, img.Title = w, TeamNames[first]+" won"
		switch r.Reason {
		case "guardian":
			img.How = "The " + strings.TrimSuffix(TeamNames[1-first], " Team") + " Guardian fell"
		default:
			if how := resultHow(r.Reason, w, r.Kills, r.KillsKnown, r.Bindings); strings.HasPrefix(how, "Team ") {
				img.How = teamWords.Replace(how)
			}
		}
	}
	img.Line = fmt.Sprintf("%d to %d in %s", kills[first], kills[1-first], clock(r.Duration))
	return img
}

// shown is the picture with or without the players' names.
func (i ResultImage) shown(names bool) ResultImage {
	if !names {
		i.Rows = slices.Clone(i.Rows)
		for k := range i.Rows {
			i.Rows[k].Name = ""
		}
	}
	return i
}

// cardMessage is the card style's post; text is the text style's, whose rows it shows when there is no picture. It is
// drawn in the webhook's own goroutine, so no match waits for it.
func (hg *hostedGame) cardMessage(rp *ResultPosts, r matchResult, text discordhook.Message) discordhook.Message {
	e := text.Embeds[0]
	e.Title, e.Color = r.Kind+": no winner", lobbyGray
	if w := r.WinnerTeam; w == 1 || w == 2 {
		e.Title, e.Color = r.Kind+": "+TeamNames[w-1]+" won", teamColors[w-1]
	}
	e.Footer = &discordhook.Footer{Text: "Unofficial, made by fans"}
	return discordhook.Message{Build: func() discordhook.Message {
		m := discordhook.Message{Silent: true}
		if r.Rows != nil {
			img, err := drawResult(rp.Image, r.card())
			if err == nil {
				name := fmt.Sprintf("match-%d.jpg", r.GameID)
				e.Description, e.Timestamp, e.Fields, e.Image = "", "", nil, &discordhook.Image{URL: discordhook.AttachmentURL(name)}
				m.Embeds = []discordhook.Embed{e}
				m.Files = []discordhook.File{{Name: name, ContentType: "image/jpeg", Data: img}}
				return m
			}
			hg.s.Log.Logf("blaze", "   game %d: result as text: no scoreboard picture (%v)", r.GameID, err)
		}
		e.Description = teamWords.Replace(e.Description)
		e.Fields = slices.Clone(e.Fields)
		for i := range e.Fields {
			e.Fields[i].Name = teamWords.Replace(e.Fields[i].Name)
		}
		m.Embeds = []discordhook.Embed{e}
		return m
	}}
}

// endLobbyPost ends the game's lobby message with its match: r's full scoreboard, and posted, the result's own post
// (nil: none).
func (hg *hostedGame) endLobbyPost(r matchResult, rec historyRecord, names map[int64]string, posted *discordhook.Ref) {
	if hg.custom == nil {
		return
	}
	over := LobbyOver{Done: true, Winner: r.WinnerTeam, Length: r.Duration, At: r.At}
	if d := hg.s.discordLobbies.Load(); d != nil && names != nil {
		r.Rows = resultRows(rec.Seats, names, true, hg.s.Content, hg.s.itemTitles())
		img := r.card()
		over.Result = &img
	}
	hg.mu.Lock()
	hg.over = over
	hg.mu.Unlock()
	hg.s.discordLobbies.Load().Ended(hg.game.ID, posted)
}

// isPrivate is private, for callers without hg.mu.
func (hg *hostedGame) isPrivate() bool {
	hg.mu.Lock()
	defer hg.mu.Unlock()
	return hg.custom != nil && hg.private()
}
