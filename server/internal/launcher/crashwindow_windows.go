package launcher

import (
	"strings"
	"syscall"
	"unsafe"
)

// crashSender is the program of the game's crash window; the crashing game starts it.
const crashSender = "CrashSender1402.exe"

// crashWindow reports whether the game (its process id, also after its end) has a crash window open.
func crashWindow(game int) bool {
	snap, err := syscall.CreateToolhelp32Snapshot(syscall.TH32CS_SNAPPROCESS, 0)
	if err != nil {
		return false
	}
	defer syscall.CloseHandle(snap)
	var e syscall.ProcessEntry32
	e.Size = uint32(unsafe.Sizeof(e))
	for err = syscall.Process32First(snap, &e); err == nil; err = syscall.Process32Next(snap, &e) {
		if int(e.ParentProcessID) == game && strings.EqualFold(syscall.UTF16ToString(e.ExeFile[:]), crashSender) {
			return true
		}
	}
	return false
}
