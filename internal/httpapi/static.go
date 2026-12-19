package httpapi

import (
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strings"
)

// uploadsHandler serves public uploads (avatars, product images).
//   - no directory listings
//   - "secure/" (encrypted chat & dispute files) is never served directly;
//     those go through the authenticated download endpoints
//   - long-lived cache: file names are random ids, never overwritten
func uploadsHandler(dir string) http.Handler {
	root := http.Dir(dir)
	fs := http.FileServer(root)
	return http.StripPrefix("/uploads/", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		p := path.Clean("/" + r.URL.Path)
		if p == "/" || strings.HasSuffix(r.URL.Path, "/") ||
			p == "/secure" || strings.HasPrefix(p, "/secure/") {
			http.NotFound(w, r)
			return
		}
		f, err := root.Open(p)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		st, err := f.Stat()
		_ = f.Close()
		if err != nil || st.IsDir() {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Cache-Control", "public, max-age=604800")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		fs.ServeHTTP(w, r)
	}))
}

// spaHandler serves the built Vue app (web/dist). Unknown paths fall back to
// index.html so client-side routes such as /admin or /chat work on reload.
// Hashed files under /assets/ are cached forever; index.html never is.
func spaHandler(dist string) http.Handler {
	index := filepath.Join(dist, "index.html")
	fs := http.FileServer(http.Dir(dist))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.NotFound(w, r)
			return
		}
		p := path.Clean("/" + r.URL.Path)
		if p != "/" {
			if st, err := os.Stat(filepath.Join(dist, filepath.FromSlash(p))); err == nil && !st.IsDir() {
				if strings.HasPrefix(p, "/assets/") {
					w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
				}
				fs.ServeHTTP(w, r)
				return
			}
			// Missing asset → real 404, not the HTML shell.
			if strings.HasPrefix(p, "/assets/") {
				http.NotFound(w, r)
				return
			}
		}
		w.Header().Set("Cache-Control", "no-cache")
		http.ServeFile(w, r, index)
	})
}
