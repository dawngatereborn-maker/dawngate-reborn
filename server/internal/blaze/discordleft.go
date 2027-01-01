package blaze

import (
	"slices"
	"time"

	"dawngate/server/internal/discordhook"
)

// clearLeftPosts removes e's messages the last run left open (it crashed: their lobbies, matches or queue ended with
// it, and a Join button is dead). What can't be removed yet, such as while Discord can't be reached, is tried again
// after a minute, then after twice as long and so on.
func clearLeftPosts(hook queueHook, after func(time.Duration, func()), logf func(string, ...any), open *discordhook.OpenPosts, e discordhook.Event) {
	left := open.IDs(e)
	if len(left) == 0 {
		return
	}
	logf("discord %s posts: removing %d the last run left open", e, len(left))
	var try func(wait time.Duration)
	try = func(wait time.Duration) {
		for _, id := range left {
			hook.Delete(discordhook.RefOf(id))
		}
		after(wait, func() {
			still := open.IDs(e)
			left = slices.DeleteFunc(left, func(id string) bool { return !slices.Contains(still, id) })
			if len(left) > 0 {
				try(2 * wait)
			}
		})
	}
	try(time.Minute)
}
