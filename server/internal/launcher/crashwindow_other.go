//go:build !windows

package launcher

// crashWindow: the game's crash window is Windows only.
func crashWindow(int) bool { return false }
