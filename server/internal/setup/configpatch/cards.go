package configpatch

import (
	"fmt"
	"strings"
)

// The config script of Config.package (instance 9A06678C) gives a graphics card its level (gpuLevelHigh, gpuLevelMedium,
// gpuLevelLow or gpuLevelBelow) by its name; a player without saved settings starts with that level's options and
// resolution. EA's table ends about 2014 and gives every card it doesn't know gpuLevelLow, so an RTX or RX card started
// on Low at 1024x768 pixels. addCardLevels puts the rules below in front of the table of each vendor. The first rule that
// matches wins, so a family is named once, with its weak members before it; cards of a later year fall under their
// family's rule. * is any text, ? one character.
//
// Settings a player has saved stay: the levels are only the defaults.

// anisotropicName is the texture manager's anisotropic filtering, false in the app properties of build 854.
const anisotropicName = "TMAnisotropic"

var anisotropicID = uint32(0x05C9621F)

// lowResolution is the most pixels the game picks as the first resolution on gpuLevelLow (EA's: 1024 * 768, less than
// any 16:9 resolution from 1280x720 up).
const lowResolution = "1600 * 900"

const cardScript = 0x9A06678C

type cardRule struct{ pattern, level string }

// cardRules are the added rules by the script's vendor flag.
var cardRules = []struct {
	vendor string
	rules  []cardRule
}{
	{"isNvidia", nvidiaCards},
	{"isAMD", amdCards},
	{"isIntel", intelCards},
}

var nvidiaCards = []cardRule{
	{"*RTX*", "High"},
	{"*TITAN*", "High"},
	{"*GTX 16*", "High"},
	{"*GTX 10*", "High"},
	{"*GTX 9*", "High"},
	{"*GTX 75*", "High"},
	{"*GTX 745*", "Medium"},
	{"*GT 1010*", "Medium"},
	{"*GT 1030*", "Medium"},
	{"*GeForce MX*", "Medium"},
	{"*GeForce 9?0M*", "Medium"},
	{"*GeForce 940MX*", "Medium"},
	{"*Quadro P*", "Medium"},
	{"*Quadro T*", "Medium"},
}

var amdCards = []cardRule{
	{"*Vega 3 *", "Low"},
	{"*Vega 2 *", "Low"},
	{"*Vega*Graphics*", "Medium"},
	{"*Vega*", "High"},
	{"*RX 460*", "Medium"},
	{"*RX 540*", "Medium"},
	{"*RX 550*", "Medium"},
	{"*RX 560*", "Medium"},
	{"*RX 6?0*Series*", "Medium"},
	{"*RX 640*", "Medium"},
	{"*RX *", "High"},
	{"*R9 *", "High"},
	{"*R7 2*", "Medium"},
	{"*R7 3*", "Medium"},
	{"*Radeon VII*", "High"},
	{"*8050S*", "High"},
	{"*8060S*", "High"},
	{"*Radeon ?40M*", "Medium"},
	{"*Radeon ?60M*", "Medium"},
	{"*Radeon ?80M*", "Medium"},
	{"*Radeon 890M*", "Medium"},
	{"*Radeon(TM) ?40M*", "Medium"},
	{"*Radeon(TM) ?60M*", "Medium"},
	{"*Radeon(TM) ?80M*", "Medium"},
	{"*Radeon(TM) 890M*", "Medium"},
	{"*Radeon Graphics*", "Medium"},
	{"*Radeon(TM) Graphics*", "Medium"},
}

// Intel's UHD and HD Graphics aren't named: gpuLevelLow is right for them.
var intelCards = []cardRule{
	{"*Arc(TM) A3*", "Medium"},
	{"*Arc(TM) A*", "High"},
	{"*Arc(TM) B*", "High"},
	{"*Arc*", "Medium"},
	{"*Iris*", "Medium"},
}

// addCardLevels is the config script with cardRules and lowResolution; other entries unchanged. A script without exactly
// one place for each is refused (not build 854's config).
func addCardLevels(text string, instance uint64, res *Result, where string) (string, error) {
	if instance != cardScript {
		return text, nil
	}
	nl := "\n"
	if strings.Contains(text, "\r\n") {
		nl = "\r\n"
	}
	insert := func(anchor, with string) error {
		if n := strings.Count(text, anchor); n != 1 {
			return fmt.Errorf("configpatch: %s: %q is there %d times, expected once; not patching an unknown config", where, anchor, n)
		}
		text = strings.Replace(text, anchor, with, 1)
		return nil
	}
	for _, v := range cardRules {
		var b strings.Builder
		anchor := "if ($" + v.vendor + ")" + nl
		b.WriteString(anchor)
		for _, r := range v.rules {
			fmt.Fprintf(&b, "    create check(\"%s\" $gpuLevel%s)%s", r.pattern, r.level, nl)
		}
		if err := insert(anchor, b.String()); err != nil {
			return "", err
		}
		res.Changes = append(res.Changes, fmt.Sprintf("%s card table %s: + %d rules", where, v.vendor, len(v.rules)))
	}
	const target = "seti resolutionTarget (1024 * 768)"
	if err := insert(target, "seti resolutionTarget ("+lowResolution+")"); err != nil {
		return "", err
	}
	res.Changes = append(res.Changes, fmt.Sprintf("%s first resolution on Low: 1024 * 768 -> %s", where, lowResolution))
	return text, nil
}
