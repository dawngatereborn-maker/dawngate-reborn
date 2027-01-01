package web

import (
	"embed"
	"io/fs"
	"regexp"
	"strings"
)

// The home page's pictures and buttons (www/home-art, www/home-ui) beside home.html, and the Help page's (www/help-art)
// beside help.html. They are built-in answers as the pages are, so Start-Client shows the whole page from its own copy.

//go:embed www/home-art www/home-ui www/help-art
var homeFiles embed.FS

func init() {
	err := fs.WalkDir(homeFiles, "www", func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		body, err := homeFiles.ReadFile(path)
		if err != nil {
			return err
		}
		name := "/common/" + strings.TrimPrefix(path, "www/")
		kind := "image/jpeg"
		if strings.HasSuffix(name, ".png") {
			kind = "image/png"
		}
		Builtins = append(Builtins, Builtin{Suffix: name, ContentType: kind, Body: body, Path: webContentRoot + name})
		return nil
	})
	if err != nil {
		panic(err) // embedded at build time
	}
}

// homeNews are the home page's news: the feed's two JSON files and the JPEG pictures it saved for them (dgserver --www).
var homeNews = regexp.MustCompile(`^/` + webContentRoot + `/common/news/((patches|community)\.json|(covers/)?img/[A-Za-z0-9_-]+\.jpg)$`)

// IsHomeNews says whether a request path (without its query) is one of the home page's news files. The page puts their
// text into the document as text.
func IsHomeNews(path string) bool { return homeNews.MatchString(path) }
