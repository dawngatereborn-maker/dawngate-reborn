package scoreboard

import (
	"bytes"
	"fmt"
	"image"
	"image/color"
	stddraw "image/draw"
	"image/jpeg"
	"strconv"

	"golang.org/x/image/font/sfnt"
)

// Result is a finished match in the lobby picture's look: its headline ("Mortal Team won"), a line ("32 to 20 in
// 32:10"), how it ended ("" unknown), the teams' names and the board. A player who left isn't marked.
type Result struct {
	Board
	Title, Line, How string
	Names            [2]string
}

// The result's layout in pixels, LobbyWidth wide.
const (
	resHeader = 236
	resGap    = 16
	resHead   = 64
	resRow    = 84
	resFace   = 72
	resItem   = 44
	resEdge   = 20
)

// resNumbers are the right ends of K/D/A, CS and vim.
var resNumbers = [3]int{464, 532, 624}

// ResultHeight is the picture's height for the rows of each team.
func ResultHeight(team1, team2 int) int {
	return resHeader + 2*resHead + resGap + (team1+team2)*resRow + resEdge
}

// ResultJPEG draws the result and encodes it.
func (l *LobbyRenderer) ResultJPEG(b Result) ([]byte, error) {
	img, err := l.DrawResult(b)
	if err != nil {
		return nil, err
	}
	var out bytes.Buffer
	err = jpeg.Encode(&out, img, &jpeg.Options{Quality: 90})
	return out.Bytes(), err
}

// DrawResult draws the result.
func (l *LobbyRenderer) DrawResult(b Result) (*image.RGBA, error) {
	r := l.r
	r.mu.Lock()
	defer r.mu.Unlock()
	var title, line, team, label, win, kda, num, name, sub, level face
	for _, s := range []struct {
		dst   *face
		f, fb *sfnt.Font
		size  float64
	}{{&title, r.headF, r.fbHead, 62}, {&line, r.textF, r.fbText, 38}, {&team, r.headF, r.fbHead, 35}, {&label, r.textF, r.fbText, 25},
		{&win, r.textF, r.fbText, 33}, {&kda, l.bold, r.fbHead, 30}, {&num, r.textF, r.fbText, 28}, {&name, r.textF, r.fbText, 34},
		{&sub, r.textF, r.fbText, 26}, {&level, l.bold, r.fbHead, 24}} {
		f, err := newFace(s.f, s.fb, s.size)
		if err != nil {
			return nil, err
		}
		*s.dst = f
	}
	var teams [2][]Row
	for _, row := range b.Rows {
		if t := row.Team - 1; (t == 0 || t == 1) && len(teams[t]) < maxRows {
			teams[t] = append(teams[t], row)
		}
	}
	img := image.NewRGBA(image.Rect(0, 0, LobbyWidth, ResultHeight(len(teams[0]), len(teams[1]))))
	fill(img, img.Rect, lobBack)
	l.drawHeader(img, resHeader, 0.2, 0.66)
	r.text(img, title, 40, 107, r.fit(title, b.Title, lobTitleW), lobCream)
	r.text(img, line, 40, 168, r.fit(line, b.Line, lobTitleW), lobCream)
	r.text(img, line, 40, 214, r.fit(line, b.How, lobTitleW), color.RGBA{0xb2, 0xaa, 0xa0, 0xff})
	y := resHeader
	for t, rows := range teams {
		panel := image.Rect(resEdge, y, LobbyWidth-resEdge, y+resHead+len(rows)*resRow)
		gradient(img, image.Rect(panel.Min.X, y, panel.Max.X, y+40), lobPiece[t], 10)
		gradient(img, image.Rect(panel.Min.X, y+4, panel.Max.X, panel.Max.Y), lobTeam[t], 10)
		muted := mix(lobWhite, lobTeam[t][1], 0.72)
		r.text(img, team, panel.Min.X+20, y+44, b.Names[t], color.White)
		for i, s := range []string{"K/D/A", "CS", "Vim"} {
			r.text(img, label, resNumbers[i]-r.measure(label, s), y+41, s, muted)
		}
		if b.Winner == t+1 {
			const s = "Victory"
			r.text(img, win, panel.Max.X-14-r.measure(win, s), y+43, s, lobCrown)
		}
		y += resHead
		for _, row := range rows {
			l.resultRow(img, panel, y, row, muted, name, sub, kda, num, level)
			y += resRow
		}
		y += resGap
	}
	return img, nil
}

func (l *LobbyRenderer) resultRow(img *image.RGBA, panel image.Rectangle, y int, row Row, muted color.RGBA, name, sub, kda, num, level face) {
	r := l.r
	fillOver(img, image.Rect(panel.Min.X, y, panel.Max.X, y+1), color.RGBA{0xff, 0xff, 0xff, 0x12})
	pic := image.Rect(panel.Min.X+12, y+6, panel.Min.X+12+resFace, y+6+resFace)
	r.picture(img, pic, r.art("p", r.portDir, row.Portrait, resFace))
	if row.Result && row.Level > 0 {
		badge := image.Rect(pic.Max.X-34, pic.Max.Y-28, pic.Max.X, pic.Max.Y)
		fillOver(img, badge, color.RGBA{0x0c, 0x0b, 0x0d, 0xe6})
		r.centred(img, level, badge.Min.X+17, baseline(level, badge.Min.Y, 28), strconv.FormatInt(row.Level, 10), lobWhite)
	}
	who, c := row.Name, lobWhite
	switch {
	case row.Bot:
		who, c = "Bot", muted
	case who == "":
		who = "Player"
	}
	const nameX, nameW = 112, 204
	if row.Shaper == "" {
		r.text(img, name, nameX, baseline(name, y, resRow), r.fit(name, who, nameW), c)
	} else {
		r.text(img, name, nameX, y+38, r.fit(name, who, nameW), c)
		r.text(img, sub, nameX, y+68, r.fit(sub, row.Shaper, nameW), muted)
	}
	numbers := [3]string{"–", "–", "–"}
	if row.Result {
		numbers = [3]string{fmt.Sprintf("%d/%d/%d", row.Kills, row.Deaths, row.Assists), strconv.FormatInt(row.CS, 10),
			fmt.Sprintf("%.1fk", float64(row.Vim)/1000)}
	}
	for i, s := range numbers {
		f := num
		if i == 0 {
			f = kda
		}
		r.text(img, f, resNumbers[i]-r.measure(f, s), baseline(f, y, resRow), s, lobWhite)
	}
	x := panel.Max.X - 14 - (Slots*resItem + (Slots-1)*4 + 8)
	for s, file := range row.Items {
		if s == ItemSlots {
			x += 8
		}
		r.picture(img, image.Rect(x, y+20, x+resItem, y+20+resItem), r.art("i", r.iconDir, file, resItem))
		x += resItem + 4
	}
}

// picture draws pic in rc; nil: an empty box.
func (r *Renderer) picture(img *image.RGBA, rc image.Rectangle, pic image.Image) {
	if pic == nil {
		fillOver(img, rc, color.RGBA{0xff, 0xff, 0xff, 0x14})
		fillOver(img, rc.Inset(1), color.RGBA{0, 0, 0, 0x60})
		return
	}
	stddraw.Draw(img, rc, pic, pic.Bounds().Min, stddraw.Over)
}
