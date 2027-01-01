package configpatch

import (
	"path"
	"strings"
	"testing"
)

const cardText = "define check(cardString level)\r\nenddef\r\nif ($isNvidia)\r\n    a\r\nendif\r\nif ($isAMD)\r\n    b\r\nendif\r\n" +
	"if ($isIntel)\r\n    c\r\nendif\r\nseti resolutionTarget (1024 * 768) # 4x3\r\nsetOption OptionFilterPingSpam $Off\r\n"

func TestAddCardLevels(t *testing.T) {
	var res Result
	got, err := addCardLevels(cardText, cardScript, &res, "w")
	if err != nil || len(res.Changes) != 4 {
		t.Fatalf("%v %q", err, res.Changes)
	}
	for _, want := range []string{
		"if ($isNvidia)\r\n    create check(\"*RTX*\" $gpuLevelHigh)\r\n",
		"$gpuLevelMedium)\r\n    b\r\n",
		"seti resolutionTarget (1600 * 900) # 4x3\r\n",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("no %q in %q", want, got)
		}
	}
	if strings.Count(got, "\n") != strings.Count(got, "\r\n") {
		t.Error("line ends")
	}
	if same, err := addCardLevels(cardText, 1, &res, "w"); err != nil || same != cardText {
		t.Error("another entry changed")
	}
	if _, err := addCardLevels("if ($isNvidia)\r\n", cardScript, &res, "w"); err == nil {
		t.Error("an unknown script was patched")
	}
}

// Card names as Direct3D gives them, against the added rules alone; "" is left to the game's own table.
func TestCardRules(t *testing.T) {
	vendors := map[string][]cardRule{}
	for _, v := range cardRules {
		vendors[v.vendor] = v.rules
	}
	for _, c := range []struct{ vendor, name, want string }{
		{"isNvidia", "NVIDIA GeForce RTX 5080", "High"},
		{"isNvidia", "NVIDIA GeForce RTX 3050 Laptop GPU", "High"},
		{"isNvidia", "NVIDIA GeForce GTX 1650", "High"},
		{"isNvidia", "NVIDIA GeForce GTX 1060 6GB", "High"},
		{"isNvidia", "NVIDIA GeForce GTX 970", "High"},
		{"isNvidia", "NVIDIA GeForce GTX 750 Ti", "High"},
		{"isNvidia", "NVIDIA TITAN X (Pascal)", "High"},
		{"isNvidia", "NVIDIA GeForce GT 1030", "Medium"},
		{"isNvidia", "NVIDIA GeForce MX450", "Medium"},
		{"isNvidia", "NVIDIA GeForce 920M", "Medium"},
		{"isNvidia", "NVIDIA GeForce GTX 770", ""},
		{"isNvidia", "NVIDIA GeForce 210", ""},
		{"isNvidia", "NVIDIA GeForce 9400 GT", ""},
		{"isAMD", "AMD Radeon RX 9070 XT", "High"},
		{"isAMD", "AMD Radeon RX 6600", "High"},
		{"isAMD", "Radeon RX 580 Series", "High"},
		{"isAMD", "Radeon RX 550 Series", "Medium"},
		{"isAMD", "AMD Radeon R9 200 Series", "High"},
		{"isAMD", "AMD Radeon(TM) RX Vega 10 Graphics", "Medium"},
		{"isAMD", "AMD Radeon(TM) Vega 3 Graphics", "Low"},
		{"isAMD", "AMD Radeon(TM) Graphics", "Medium"},
		{"isAMD", "AMD Radeon 780M Graphics", "Medium"},
		{"isAMD", "AMD Radeon HD 6450", ""},
		{"isIntel", "Intel(R) Arc(TM) B580 Graphics", "High"},
		{"isIntel", "Intel(R) Arc(TM) A370M Graphics", "Medium"},
		{"isIntel", "Intel(R) Arc(TM) 140V GPU (16GB)", "Medium"},
		{"isIntel", "Intel(R) Iris(R) Xe Graphics", "Medium"},
		{"isIntel", "Intel(R) UHD Graphics 620", ""},
		{"isIntel", "Intel(R) HD Graphics 4600", ""},
	} {
		got := ""
		for _, r := range vendors[c.vendor] {
			if ok, err := path.Match(r.pattern, strings.ReplaceAll(c.name, "/", " ")); err != nil {
				t.Fatal(err)
			} else if ok {
				got = r.level
				break
			}
		}
		if got != c.want {
			t.Errorf("%s: %q, want %q", c.name, got, c.want)
		}
	}
}

func TestAnisotropic(t *testing.T) {
	var res Result
	got, err := patchText("property TMAnisotropic    0x05c9621f bool false\r\n", Defaults(), &res, "w")
	if err != nil || got != "property TMAnisotropic    0x05c9621f bool true\r\n" {
		t.Errorf("text %q %v", got, err)
	}
	b, err := patchBinary(boolOptionSetting(anisotropicID, 0), Defaults(), &res, "w")
	if err != nil || b == nil || b[len(b)-1] != 1 {
		t.Errorf("binary % x %v", b, err)
	}
	if again, err := patchBinary(b, Defaults(), &res, "w"); err != nil || again != nil {
		t.Errorf("patched twice: % x %v", again, err)
	}
}
