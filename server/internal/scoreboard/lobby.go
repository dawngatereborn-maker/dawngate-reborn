package scoreboard

import (
	"bytes"
	"fmt"
	"image"
	"image/color"
	stddraw "image/draw"
	"image/jpeg"
	_ "image/png"
	"math"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"golang.org/x/image/draw"
	"golang.org/x/image/font/gofont/gobold"
	"golang.org/x/image/font/gofont/goregular"
	"golang.org/x/image/font/opentype"
	"golang.org/x/image/font/sfnt"
	"golang.org/x/image/vector"

	"dawngate/server/internal/content"
)

// The lobby picture of the Discord lobby post's card: a header with the lobby's name over the game's art, a bar with a
// piece per seat, and the two teams side by side with each player's own icon, a crown for the host and dashed empty
// seats. It works without any art (Go's fonts, a plain header, a letter for an icon); with it, it uses, beside the
// content file, the operator's lobbyart folder (LobbyArt) and the launcher's fonts. None of it is in git.

// Files in content.LobbyArtDir, each optional: the header's picture (its left third lies under the name), the text
// face and the heading face.
const (
	LobbyHeader   = "header.jpg"
	LobbyTextFont = "Hybrid_Medium.ttf"
	LobbyHeadFont = "MasonSanAltBol.ttf"
	LobbyBoldFont = "Hybrid_Bold.ttf"
)

// LobbyFace is a player: Icon is its picture (nil: the name's first letter), Sub the line under the name (the Shaper;
// "" none) and Score at that line's end ("9/4/14").
type LobbyFace struct {
	Name, Sub, Score string
	Host             bool
	Icon             image.Image
}

// Lobby is what the picture shows. Winner 1 or 2 frames that team and dims the other. Empty is what a seat without a
// player says ("Open seat"; "Bot" also draws one); Counts shows each team's "4/5".
type Lobby struct {
	Title, Line string
	TeamCap     int
	Names       [2]string
	Teams       [2][]LobbyFace
	Winner      int
	Empty       string
	Counts      bool
}

// LobbyRenderer draws lobbies; safe for concurrent use.
type LobbyRenderer struct {
	r      *Renderer
	header image.Image
	bold   *sfnt.Font // the scores
	Note   string     // what it draws with, for the start-up log
}

// LoadLobby is a renderer from the art beside a content file; whatever is missing is left out.
func LoadLobby(contentFile string) *LobbyRenderer {
	dir, fonts := "", ""
	if contentFile != "" {
		dir, fonts = content.LobbyArtDir(contentFile), content.FontDir(contentFile)
	}
	var used []string
	pick := func(fallback []byte, files ...string) *sfnt.Font {
		for _, f := range files {
			if f == "" || contentFile == "" {
				continue
			}
			if ft, err := loadFont(f); err == nil {
				used = append(used, filepath.Base(f))
				return ft
			}
		}
		ft, _ := opentype.Parse(fallback)
		used = append(used, "Go's font")
		return ft
	}
	text := pick(goregular.TTF, filepath.Join(dir, LobbyTextFont), filepath.Join(fonts, TextFont))
	head := pick(gobold.TTF, filepath.Join(dir, LobbyHeadFont), filepath.Join(fonts, HeadFont))
	bold := text // beside a text face of the operator's own, never another family's
	if f := filepath.Join(dir, LobbyBoldFont); contentFile != "" {
		if ft, err := loadFont(f); err == nil {
			bold = ft
		}
	}
	icons, portraits := "", ""
	if contentFile != "" {
		icons, portraits = content.IconDir(contentFile), content.PortraitDir(contentFile)
	}
	l := &LobbyRenderer{r: New(text, head, icons, portraits), bold: bold}
	if b, err := os.ReadFile(filepath.Join(dir, LobbyHeader)); err == nil && contentFile != "" {
		if cfg, _, err := image.DecodeConfig(bytes.NewReader(b)); err == nil && cfg.Width <= 4096 && cfg.Height <= 4096 {
			if im, _, err := image.Decode(bytes.NewReader(b)); err == nil {
				l.header = im
				used = append(used, LobbyHeader)
			}
		}
	}
	l.Note = strings.Join(used, ", ")
	return l
}

// The picture's layout in pixels: twice the size Discord shows it at.
const (
	LobbyWidth  = 1120
	lobHeader   = 322
	lobBarY     = 326
	lobBarH     = 10
	lobTeamsY   = 372
	lobEdge     = 20
	lobGap      = 16
	lobTeamHead = 80
	lobRow      = 105
	lobIcon     = 87
	maxLobbyCap = 10
	lobTitleW   = 560
)

var (
	lobBack  = color.RGBA{0x0c, 0x0b, 0x0d, 0xff}
	lobPlain = color.RGBA{0x2c, 0x28, 0x2e, 0xff}
	lobCream = color.RGBA{0xff, 0xf4, 0xe2, 0xff}
	lobCrown = color.RGBA{0xff, 0xd7, 0x6a, 0xff}
	lobWhite = color.RGBA{0xff, 0xfb, 0xf5, 0xff}
	lobEmpty = color.RGBA{0x2c, 0x28, 0x2e, 0xff}
	lobTeam  = [2][2]color.RGBA{{{0x1a, 0x2f, 0x49, 0xff}, {0x12, 0x1c, 0x2b, 0xff}}, {{0x47, 0x1b, 0x1c, 0xff}, {0x25, 0x11, 0x14, 0xff}}}
	lobPiece = [2][2]color.RGBA{{{0x54, 0xa6, 0xec, 0xff}, {0x54, 0xa6, 0xec, 0xff}}, {{0xe5, 0x48, 0x3f, 0xff}, {0xe5, 0x48, 0x3f, 0xff}}}
)

// LobbyHeight is the picture's height for a team size.
func LobbyHeight(teamCap int) int { return lobTeamsY + lobTeamHead + teamCap*lobRow + lobEdge }

// JPEG draws the lobby and encodes it.
func (l *LobbyRenderer) JPEG(b Lobby) ([]byte, error) {
	img, err := l.Draw(b)
	if err != nil {
		return nil, err
	}
	var out bytes.Buffer
	err = jpeg.Encode(&out, img, &jpeg.Options{Quality: 90})
	return out.Bytes(), err
}

// Draw draws the lobby.
func (l *LobbyRenderer) Draw(b Lobby) (*image.RGBA, error) {
	r := l.r
	r.mu.Lock()
	defer r.mu.Unlock()
	mk := newFace
	var title, line, team, count, name, sub, bold face
	for _, s := range []struct {
		dst   *face
		f, fb *sfnt.Font
		size  float64
	}{{&title, r.headF, r.fbHead, 70}, {&line, r.textF, r.fbText, 40}, {&team, r.headF, r.fbHead, 38},
		{&count, r.textF, r.fbText, 32}, {&name, r.textF, r.fbText, 42}, {&sub, r.textF, r.fbText, 32}, {&bold, l.bold, r.fbHead, 32}} {
		f, err := mk(s.f, s.fb, s.size)
		if err != nil {
			return nil, err
		}
		*s.dst = f
	}
	cap := min(max(b.TeamCap, len(b.Teams[0]), len(b.Teams[1]), 1), maxLobbyCap)
	img := image.NewRGBA(image.Rect(0, 0, LobbyWidth, LobbyHeight(cap)))
	fill(img, img.Rect, lobBack)
	l.drawHeader(img, lobHeader, 0.5, 0.62)
	shadow := color.RGBA{0, 0, 0, 0xc0}
	head := title // the title keeps clear of the art on the right: smaller, then cut
	for size := 64.0; size >= 46 && r.measure(head, b.Title) > lobTitleW; size -= 6 {
		f, err := mk(r.headF, r.fbHead, size)
		if err != nil {
			return nil, err
		}
		head = f
	}
	text := r.fit(head, b.Title, lobTitleW)
	r.text(img, head, 47, 119, text, shadow)
	r.text(img, head, 44, 116, text, lobCream)
	// two lines: where and how, then who
	where, who := "", b.Line
	if i := strings.LastIndex(b.Line, " · "); i >= 0 {
		where, who = b.Line[:i], b.Line[i+len(" · "):]
	}
	for i, l := range []string{who, where} {
		y, c := 206+i*54, []color.RGBA{lobCream, mix(lobCream, lobBack, 0.68)}[i]
		r.text(img, line, 46, y+2, l, shadow)
		r.text(img, line, 44, y, l, c)
	}
	// a piece per seat, Mortal's players first, then Spirit's
	n, a := 2*cap, len(b.Teams[0])
	both := a + len(b.Teams[1])
	w := float64(LobbyWidth-2*44-(n-1)*11) / float64(n)
	for i := range n {
		x := 44 + int(math.Round(float64(i)*(w+11)))
		rect := image.Rect(x, lobBarY, x+int(w), lobBarY+lobBarH)
		switch {
		case i < a:
			gradient(img, rect, lobPiece[0], 7)
		case i < both:
			gradient(img, rect, lobPiece[1], 7)
		default:
			gradient(img, rect, [2]color.RGBA{lobEmpty, lobEmpty}, 7)
		}
	}
	pw := (LobbyWidth - 2*lobEdge - lobGap) / 2
	for t := range 2 {
		x0 := lobEdge + t*(pw+lobGap)
		panel := image.Rect(x0, lobTeamsY, x0+pw, lobTeamsY+lobTeamHead+cap*lobRow)
		gradient(img, panel, lobTeam[t], 12)
		fillOver(img, image.Rect(panel.Min.X+1, panel.Min.Y+1, panel.Max.X-1, panel.Min.Y+lobTeamHead), color.RGBA{0xff, 0xff, 0xff, 0x0a})
		fill(img, image.Rect(panel.Min.X+12, panel.Min.Y, panel.Max.X-12, panel.Min.Y+4), lobPiece[t][0])
		base := baseline(count, panel.Min.Y, lobTeamHead)
		r.text(img, team, x0+24, base, b.Names[t], lobWhite)
		c, cc := "", lobWhite
		if b.Counts {
			c = fmt.Sprintf("%d/%d", len(b.Teams[t]), cap)
		} else if b.Winner == t+1 {
			c, cc = "Victory", lobCrown
		}
		r.text(img, count, panel.Max.X-24-r.measure(count, c), base, c, cc)
		for i := range cap {
			y := panel.Min.Y + lobTeamHead + i*lobRow
			fillOver(img, image.Rect(x0, y, panel.Max.X, y+1), color.RGBA{0xff, 0xff, 0xff, 0x12})
			ix, iy := x0+18, y+(lobRow-lobIcon)/2
			icon := image.Rect(ix, iy, ix+lobIcon, iy+lobIcon)
			nx, nb := ix+lobIcon+24, baseline(name, y, lobRow)
			if i >= len(b.Teams[t]) {
				dashed(img, icon, color.RGBA{0xff, 0xff, 0xff, 0x70})
				if b.Empty == "Bot" {
					robot(img, icon)
				}
				r.text(img, name, nx, nb, b.Empty, mix(lobWhite, lobTeam[t][1], 0.62))
				continue
			}
			p := b.Teams[t][i]
			fill(img, icon.Inset(-2), color.RGBA{0x0c, 0x0a, 0x0e, 0xff})
			if p.Icon != nil {
				draw.CatmullRom.Scale(img, icon, p.Icon, p.Icon.Bounds(), draw.Over, nil)
			} else {
				fill(img, icon, mix(lobPiece[t][1], lobTeam[t][1], 0.55))
				letter := "?"
				for _, c := range p.Name {
					letter = strings.ToUpper(string(c))
					break
				}
				r.centred(img, title, icon.Min.X+lobIcon/2, baseline(title, icon.Min.Y, lobIcon), letter, lobCream)
			}
			room := panel.Max.X - 24 - nx
			cy := y + (lobRow-36)/2
			if p.Sub != "" || p.Score != "" {
				nb, cy = y+48, y+16
				sb, end := y+86, panel.Max.X-24
				if p.Score != "" {
					end -= r.measure(bold, p.Score)
					r.text(img, bold, end, sb, p.Score, lobWhite)
					end -= 12
				}
				r.text(img, sub, nx, sb, r.fit(sub, p.Sub, end-nx), mix(lobWhite, lobTeam[t][1], 0.76))
			}
			if p.Host {
				room -= 58
				crown(img, panel.Max.X-24-44, cy)
			}
			r.text(img, name, nx, nb, r.fit(name, p.Name, room), lobWhite)
		}
		if b.Winner == t+1 {
			frame(img, panel, 12, 4, lobCrown)
		} else if b.Winner == 2-t {
			dim(img, panel)
		}
	}
	return img, nil
}

// newFace is f at size, fb for the characters it lacks.
func newFace(f, fb *sfnt.Font, size float64) (face, error) {
	m, err := opentype.NewFace(f, &opentype.FaceOptions{Size: size, DPI: 72})
	if err != nil {
		return face{}, err
	}
	g, err := opentype.NewFace(fb, &opentype.FaceOptions{Size: size, DPI: 72})
	return face{main: m, fb: g, font: f}, err
}

// frame draws a rounded frame w wide inside rc.
func frame(img *image.RGBA, rc image.Rectangle, radius, w float64, c color.RGBA) {
	cx, cy := float64(rc.Min.X+rc.Max.X)/2, float64(rc.Min.Y+rc.Max.Y)/2
	hx, hy := float64(rc.Dx())/2-radius, float64(rc.Dy())/2-radius
	for y := rc.Min.Y; y < rc.Max.Y; y++ {
		for x := rc.Min.X; x < rc.Max.X; x++ {
			qx, qy := math.Abs(float64(x)+0.5-cx)-hx, math.Abs(float64(y)+0.5-cy)-hy
			// how far inside the rounded edge
			in := radius - math.Hypot(math.Max(qx, 0), math.Max(qy, 0)) - math.Min(math.Max(qx, qy), 0)
			if k := clamp(in+0.5) * clamp(w-in+0.5); k > 0 {
				img.SetRGBA(x, y, mix(c, img.RGBAAt(x, y), k))
			}
		}
	}
}

// dim takes color and light from the team that lost.
func dim(img *image.RGBA, rc image.Rectangle) {
	for y := rc.Min.Y; y < rc.Max.Y; y++ {
		for x := rc.Min.X; x < rc.Max.X; x++ {
			c := img.RGBAAt(x, y)
			g := 0.299*float64(c.R) + 0.587*float64(c.G) + 0.114*float64(c.B)
			f := func(v uint8) uint8 { return uint8((g + (float64(v)-g)*0.45) * 0.72) }
			img.SetRGBA(x, y, color.RGBA{f(c.R), f(c.G), f(c.B), 0xff})
		}
	}
}

// robot draws a bot's sign in an empty seat's icon.
func robot(img *image.RGBA, icon image.Rectangle) {
	c := color.RGBA{0xff, 0xff, 0xff, 0xb0}
	x, y := icon.Min.X+icon.Dx()/2, icon.Min.Y+icon.Dy()/2
	head := image.Rect(x-22, y-10, x+22, y+20)
	for _, r := range []image.Rectangle{
		{head.Min, image.Pt(head.Max.X, head.Min.Y+4)}, {image.Pt(head.Min.X, head.Max.Y-4), head.Max},
		{image.Pt(head.Min.X, head.Min.Y+4), image.Pt(head.Min.X+4, head.Max.Y-4)},
		{image.Pt(head.Max.X-4, head.Min.Y+4), image.Pt(head.Max.X, head.Max.Y-4)},
		image.Rect(x-2, y-22, x+2, y-10), image.Rect(x-11, y+2, x-6, y+7), image.Rect(x+6, y+2, x+11, y+7)} {
		fillOver(img, r, c)
	}
}

// drawHeader puts the header's art on the right, fading into the plain header under the name and into the back below:
// height high, at says which part of a taller picture shows (0 its top, 1 its bottom), from low (of the height) on it fades.
func (l *LobbyRenderer) drawHeader(img *image.RGBA, height int, at, low float64) {
	area := image.Rect(0, 0, LobbyWidth, height)
	if l.header == nil {
		gradient(img, area, [2]color.RGBA{lobPlain, lobBack}, 0)
		return
	}
	// cover: scaled to fill, centred
	sb := l.header.Bounds()
	k := math.Max(float64(area.Dx())/float64(sb.Dx()), float64(area.Dy())/float64(sb.Dy()))
	cw, ch := int(float64(area.Dx())/k), int(float64(area.Dy())/k)
	x, y := sb.Min.X+(sb.Dx()-cw)/2, sb.Min.Y+int(float64(sb.Dy()-ch)*at)
	draw.CatmullRom.Scale(img, area, l.header, image.Rect(x, y, x+cw, y+ch), draw.Src, nil)
	for y := range height {
		for x := range LobbyWidth {
			left := 1 - clamp((float64(x)-0.10*LobbyWidth)/(0.38*LobbyWidth))
			down := clamp((float64(y)/float64(height) - low) / (1 - low))
			if a := 1 - (1-0.9*left)*(1-down); a > 0 {
				img.SetRGBA(x, y, mix(lobBack, img.RGBAAt(x, y), a))
			}
		}
	}
}

func clamp(v float64) float64 { return math.Min(math.Max(v, 0), 1) }

// gradient fills a rounded rectangle from c[0] at its top to c[1], smooth at its corners.
func gradient(img *image.RGBA, rc image.Rectangle, c [2]color.RGBA, radius float64) {
	for y := rc.Min.Y; y < rc.Max.Y; y++ {
		col := mix(c[1], c[0], float64(y-rc.Min.Y)/math.Max(float64(rc.Dy()-1), 1))
		for x := rc.Min.X; x < rc.Max.X; x++ {
			dx := math.Max(float64(rc.Min.X)+radius-float64(x)-0.5, float64(x)+0.5-float64(rc.Max.X)+radius)
			dy := math.Max(float64(rc.Min.Y)+radius-float64(y)-0.5, float64(y)+0.5-float64(rc.Max.Y)+radius)
			if dx > 0 && dy > 0 {
				k := clamp(radius - math.Hypot(dx, dy) + 0.5)
				img.SetRGBA(x, y, mix(col, img.RGBAAt(x, y), k))
				continue
			}
			img.SetRGBA(x, y, col)
		}
	}
}

// dashed frames an empty seat.
func dashed(img *image.RGBA, rc image.Rectangle, c color.RGBA) {
	const dash, step = 8, 14
	for d := 0; d < rc.Dx(); d += step {
		e := min(d+dash, rc.Dx())
		fillOver(img, image.Rect(rc.Min.X+d, rc.Min.Y, rc.Min.X+e, rc.Min.Y+2), c)
		fillOver(img, image.Rect(rc.Min.X+d, rc.Max.Y-2, rc.Min.X+e, rc.Max.Y), c)
		fillOver(img, image.Rect(rc.Min.X, rc.Min.Y+d, rc.Min.X+2, rc.Min.Y+e), c)
		fillOver(img, image.Rect(rc.Max.X-2, rc.Min.Y+d, rc.Max.X, rc.Min.Y+e), c)
	}
}

// crown draws the host's crown, 44 x 36, at x, y.
func crown(img *image.RGBA, x, y int) {
	z := vector.NewRasterizer(44, 36)
	for i, p := range [][2]float32{{2, 8}, {12, 18}, {22, 1}, {32, 18}, {42, 8}, {38, 35}, {6, 35}} {
		if i == 0 {
			z.MoveTo(p[0], p[1])
		} else {
			z.LineTo(p[0], p[1])
		}
	}
	z.ClosePath()
	z.DrawOp = stddraw.Over
	z.Draw(img, image.Rect(x, y, x+44, y+36), image.NewUniform(lobCrown), image.Point{})
}

// Icons keeps decoded player icons by avatar id.
type Icons struct {
	Get func(id uint32, item string) ([]byte, error) // a PNG; item: a collection avatar's item name

	mu sync.Mutex
	m  map[uint32]image.Image
}

// Image is the icon of id, nil without one. It is read once, also when there is none.
func (c *Icons) Image(id uint32, item string) image.Image {
	if c == nil || c.Get == nil || id == 0 {
		return nil
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if im, ok := c.m[id]; ok {
		return im
	}
	var im image.Image
	if b, err := c.Get(id, item); err == nil {
		if cfg, _, err := image.DecodeConfig(bytes.NewReader(b)); err == nil && cfg.Width <= maxArtSide && cfg.Height <= maxArtSide {
			im, _, _ = image.Decode(bytes.NewReader(b))
		}
	}
	if c.m == nil || len(c.m) > 512 {
		c.m = map[uint32]image.Image{}
	}
	c.m[id] = im
	return im
}
