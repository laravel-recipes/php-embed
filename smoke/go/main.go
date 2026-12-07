// Links php-embed into a Go program through FrankenPHP, the way a Laravel for
// Go app does, then runs check.php both as an HTTP request and from the CLI.
package main

import (
	"fmt"
	"net/http/httptest"
	"os"
	"path/filepath"

	"github.com/dunglas/frankenphp"
)

func main() {
	script, _ := filepath.Abs(os.Args[1])

	if err := frankenphp.Init(frankenphp.WithNumThreads(2)); err != nil {
		fail("init: %v", err)
	}
	req, err := frankenphp.NewRequestWithContext(
		httptest.NewRequest("GET", "/"+filepath.Base(script), nil),
		frankenphp.WithRequestDocumentRoot(filepath.Dir(script), false),
	)
	if err != nil {
		fail("request: %v", err)
	}
	rec := httptest.NewRecorder()
	if err := frankenphp.ServeHTTP(rec, req); err != nil {
		fail("serve: %v", err)
	}
	fmt.Print("go http: ", rec.Body.String())
	frankenphp.Shutdown()
	if rec.Code != 200 {
		fail("status %d", rec.Code)
	}

	fmt.Print("go cli:  ")
	os.Exit(frankenphp.ExecuteScriptCLI(script, []string{os.Args[0], script}))
}

func fail(format string, args ...any) {
	fmt.Fprintf(os.Stderr, format+"\n", args...)
	os.Exit(1)
}
