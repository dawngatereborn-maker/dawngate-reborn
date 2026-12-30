package exepatch

import (
	"bytes"
	"encoding/binary"
)

// The game's manifest names no DPI awareness, so on a display scaled above 100 % (125 or 150 %, most laptops) Windows
// gives the game a smaller desktop and stretches its picture, which blurs it. This patch adds the dpiAware setting to
// the manifest: the game gets the display's real pixels, and nothing runs in the process that didn't before. "true/pm"
// is per monitor from Windows 8.1 on, so a second display with another scaling stays sharp too.
//
// The manifest is the last resource of .rsrc. The new one is longer: it ends in the section's file padding (the raw data
// goes on to 0x01C83400), and the resource's size, the resource directory's size and the section's VirtualSize grow with
// it. The section still ends in its last page, so nothing after it moves.
const (
	manifestVA      = 0x01C830B0 // the manifest's text
	manifestEntryVA = 0x01C01B88 // its IMAGE_RESOURCE_DATA_ENTRY: RVA, size, code page 0x4E4, 0
	manifestRoomEnd = 0x01C83400 // the end of .rsrc's raw data
	rsrcVA          = 0x01C01000
	rsrcVSize       = 0x82338
	rsrcName        = ".rsrc"
)

const manifestHead = `<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0"><assemblyIdentity type="win32" name="MaxisSpore.SporeLabs" version="1.0.0.0" processorArchitecture="x86"></assemblyIdentity><dependency><dependentAssembly><assemblyIdentity type="win32" name="Microsoft.VC90.CRT" version="9.0.21022.8" processorArchitecture="x86" publicKeyToken="1fc8b3b9a1e18e3b"></assemblyIdentity></dependentAssembly></dependency><trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="asInvoker" uiAccess="false"></requestedExecutionLevel></requestedPrivileges></security></trustInfo>`

const manifestTail = `</assembly>`

const manifestDPI = `<application xmlns="urn:schemas-microsoft-com:asm.v3"><windowsSettings><dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware></windowsSettings></application>`

const manifestPadding = "PADDINGXXPADDING"

// manifestOrig is the manifest and what fills the section after it, as shipped.
func manifestOrig() []byte {
	b := []byte(manifestHead + manifestTail + "PA") // the text's own padding to 8 bytes, then the section's
	n := manifestRoomEnd - manifestVA
	for i := 0; len(b) < n; i++ {
		b = append(b, manifestPadding[i%len(manifestPadding)])
	}
	return b
}

// manifestNew is the patched manifest in the same room.
func manifestNew() []byte {
	b := []byte(manifestHead + manifestDPI + manifestTail)
	if len(b) > manifestRoomEnd-manifestVA {
		panic("dpiaware: the manifest exceeds .rsrc")
	}
	return append(b, make([]byte, manifestRoomEnd-manifestVA-len(b))...)
}

func manifestEntry(size int) []byte {
	return append(append(le32(manifestVA-ImageBase), le32(uint32(size))...), append(le32(0x4E4), le32(0)...)...)
}

var (
	manifestEntryOrig = manifestEntry(len(manifestHead + manifestTail))
	manifestEntryNew  = manifestEntry(len(manifestHead + manifestDPI + manifestTail))
)

// rsrcSizes are the file offsets of .rsrc's two sizes, its VirtualSize and the resource directory's Size (ok false when
// the section isn't the build's).
func rsrcSizes(img *peImage) (vsize, dirSize int, ok bool) {
	dir := img.fileHeader + 20 + 96 + 8*2
	for _, s := range img.sections {
		if s.name == rsrcName && s.va == rsrcVA-ImageBase && binary.LittleEndian.Uint32(img.data[dir:]) == s.va {
			return s.headerAt + 8, dir + 4, true
		}
	}
	return 0, 0, false
}

// patchDPIAware writes the manifest into data (a patched copy; img is its parsed form).
func patchDPIAware(img *peImage, expect func(uint32, []byte, string) error, write func(uint32, []byte)) error {
	if err := expect(manifestVA, manifestOrig(), "the manifest"); err != nil {
		return err
	}
	if err := expect(manifestEntryVA, manifestEntryOrig, "the manifest's resource entry"); err != nil {
		return err
	}
	vsize, dirSize, ok := rsrcSizes(img)
	if !ok || binary.LittleEndian.Uint32(img.data[vsize:]) != rsrcVSize {
		return errorf("unexpected resource section for the manifest (wrong build?)")
	}
	write(manifestVA, manifestNew())
	write(manifestEntryVA, manifestEntryNew)
	end := uint32(manifestVA + len(manifestHead+manifestDPI+manifestTail) - rsrcVA)
	binary.LittleEndian.PutUint32(img.data[vsize:], end)
	binary.LittleEndian.PutUint32(img.data[dirSize:], end)
	return nil
}

// describeDPIAware is Description["dpiaware"]: "on", "as-shipped" or "unknown".
func describeDPIAware(img *peImage) string {
	text, err1 := img.bytesAt(manifestVA, manifestRoomEnd-manifestVA)
	entry, err2 := img.bytesAt(manifestEntryVA, 16)
	vsize, _, ok := rsrcSizes(img)
	if err1 != nil || err2 != nil || !ok {
		return "unknown"
	}
	size := binary.LittleEndian.Uint32(img.data[vsize:])
	switch {
	case bytes.Equal(text, manifestNew()) && bytes.Equal(entry, manifestEntryNew) && size > rsrcVSize:
		return "on"
	case bytes.Equal(text, manifestOrig()) && bytes.Equal(entry, manifestEntryOrig) && size == rsrcVSize:
		return "as-shipped"
	}
	return "unknown"
}
