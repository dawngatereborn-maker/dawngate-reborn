package blaze

import (
	"encoding/json"
	"errors"
	"time"

	"dawngate/server/internal/progress"
	"dawngate/server/internal/rating"
	"dawngate/server/internal/store"
)

// "Hide my rank" (RankChoice). Whoever hides it sees no rating, badge, place or change of it anywhere, and neither does
// anyone who looks them up; they take no place on a Leaderboard. The rating itself goes on as before: the matches count,
// the custom lobby's BALANCE reads it (ExtendedDataRating, which no screen shows), and it is there again with "Show my
// rank". A new player's rank is hidden until they ask for it; who saw a rating when the choice came keeps seeing it
// (KeepShownRanks).

// SettingShowRank is the account setting with the choice: "on" shows the rank, "off" and none hide it. Written only by
// ranks.show.
const SettingShowRank = "DGShowRank"

// CallShowRank is the UI channel's ranks.show {on}.
const CallShowRank = "ranks.show"

// settingRanksKept is the server setting KeepShownRanks leaves, with the time it ran.
const settingRanksKept = "ranks.kept"

// RankHidden says whether the account's rank is to be seen by nobody.
func (s *Server) RankHidden(acct store.Account) bool {
	return s != nil && s.RankChoice && acct.Settings[SettingShowRank] != "on"
}

// RankSetting is the account setting that a ranking asks for (store.RatingLeaderboardOf), "" without the choice.
func (s *Server) RankSetting() string {
	if s.RankChoice {
		return SettingShowRank
	}
	return ""
}

// OnRankChosen has f called after every ranks.show (the Leaderboard page's list, the top bar's badge).
func (s *Server) OnRankChosen(f func(persona int64)) { s.rankChosen.Store(&f) }

// showRank is ranks.show {on}: the choice stored, and every place that shows the rank told. The same choice again
// changes nothing, but OnRankChosen's f is told, so the caller gets its answer.
func (s *Server) showRank(user int64, args json.RawMessage) error {
	var a struct {
		On *bool `json:"on"`
	}
	if err := json.Unmarshal(args, &a); err != nil || a.On == nil {
		return errors.New("no on in the arguments")
	}
	if !s.RankChoice || s.Store == nil {
		return errors.New("no choice on this server")
	}
	acct, _, ok := s.Store.PersonaByID(user)
	if !ok {
		return store.ErrNoAccount
	}
	v := "off"
	if *a.On {
		v = "on"
	}
	if acct.Settings[SettingShowRank] != v {
		if fit, why := settingsFit(acct.Settings, map[string]string{SettingShowRank: v}); !fit {
			return errors.New("the account's settings are full (" + why + ")")
		}
		acct, err := s.Store.Update(acct.UserID, func(a *store.Account) {
			if a.Settings == nil {
				a.Settings = map[string]string{}
			}
			a.Settings[SettingShowRank] = v
		})
		if err != nil {
			return err
		}
		s.Log.Logf("blaze", "   rank: player %d shows it: %s", user, v)
		s.tellRank(user, acct)
	}
	if f := s.rankChosen.Load(); f != nil {
		(*f)(user)
	}
	return nil
}

// tellRank sends the player's extended data with or without the shown rating to their own client (the main menu's
// profile box) and to those that know them, and their custom lobby's tiles anew.
func (s *Server) tellRank(user int64, acct store.Account) {
	own := ExtendedDataUpdateNotification(user, s.userInfoOf(acct), progress.Wins(acct.Stats[progress.PlayerStats]),
		RatingValue(acct), s.ShownValue(acct))
	for _, c := range s.connsOf(user) {
		c.Push(s, ComponentUserSessions, NotifyUserSessionExtendedDataUpdate, "UserSessionExtendedDataUpdate", own)
	}
	s.refreshKnownUser(user)
	if hg := s.lobbyOf(user); hg != nil {
		hg.mu.Lock()
		if hp := hg.playerLocked(user); hp != nil {
			hp.ratingRead = false
		}
		hg.mu.Unlock()
		hg.publishLobby()
	}
}

// KeepShownRanks runs once per database, at the first start with the choice: every player who sees a rating then, in
// any game type, goes on showing it. Who has chosen already is left alone. It returns how many were kept, -1 when it ran
// before.
func (s *Server) KeepShownRanks(now time.Time) (int, error) {
	if !s.RankChoice || !s.ShowRating || s.Store == nil {
		return -1, nil
	}
	if _, _, done, err := s.Store.Setting(settingRanksKept); err != nil || done {
		return -1, err
	}
	seen := map[int64]bool{}
	var users []int64
	for _, mode := range rating.Modes() {
		rows, err := s.Store.RatingLeaderboard(mode, "", s.LeaderboardMinGames, 1<<31-1)
		if err != nil {
			return 0, err
		}
		for _, x := range rows {
			if acct, _, ok := s.Store.PersonaByID(x.PersonaID); ok && !seen[acct.UserID] && acct.Settings[SettingShowRank] == "" {
				seen[acct.UserID] = true
				users = append(users, acct.UserID)
			}
		}
	}
	return len(users), s.Store.UpdateMany(users, func(a *store.Account) { a.Settings[SettingShowRank] = "on" },
		settingRanksKept, now.UTC().Format(time.RFC3339), now)
}
