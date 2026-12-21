package server

import (
	"fmt"
	"io"
	"net/http"
	"os"
)

const builtinDecoyPage = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Welcome</title>
<style>body{font-family:system-ui,sans-serif;max-width:42rem;margin:4rem auto;padding:0 1.5rem;line-height:1.6;color:#1f2933}a{color:#2563eb}</style>
</head>
<body>
<h1>Welcome</h1>
<p>This site is currently being set up. Please check back later.</p>
<hr>
<p><small>Nothing to see here yet.</small></p>
</body>
</html>
`

// newDecoy serves a static directory when root is set, or a small built-in
// page otherwise. A real, ordinary website is much better camouflage than the
// built-in placeholder.
func newDecoy(root string) (http.Handler, error) {
	if root == "" {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/" && r.URL.Path != "/index.html" {
				http.NotFound(w, r)
				return
			}
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			_, _ = io.WriteString(w, builtinDecoyPage)
		}), nil
	}
	info, err := os.Stat(root)
	if err != nil {
		return nil, fmt.Errorf("server.decoy_root: %w", err)
	}
	if !info.IsDir() {
		return nil, fmt.Errorf("server.decoy_root: %s is not a directory", root)
	}
	return http.FileServer(http.Dir(root)), nil
}
