package main

import (
	"tack/internal/capture"
	"testing"
)

func TestCaptureShelfStartsOff(t *testing.T) {
	t.Setenv("TACK_CONFIG", t.TempDir()+"/config.json")
	a := &app{}
	a.load()
	if !a.firstRun || captureOptions(a.cfg.Capture).ShelfMode != "off" {
		t.Fatal("a new installation should start with the shelf disabled")
	}
	for _, mode := range []string{"preview", "mini", "hanging", "off"} {
		if capture.NormalizeConfig(capture.Config{ShelfMode: mode}).ShelfMode != mode {
			t.Errorf("lost saved shelf mode %q", mode)
		}
	}
}

func TestCapturePreferences(t *testing.T) {
	c := capture.DefaultConfig()
	c.Hover = true
	c.DoubleCopy = false
	c.DoublePin = true
	c.Shortcut = "Ctrl+Super+F1"
	c.ShelfMode = "mini"
	c.ShelfCorner = "bottomLeft"
	data, err := exportFullConfigJSON(config{Capture: c})
	if err != nil {
		t.Fatal(err)
	}
	cfg, err := importFullConfigJSON(data, config{})
	if err != nil || cfg.Capture != c {
		t.Fatalf("round trip: %+v %v", cfg.Capture, err)
	}
	cfg, err = importFullConfigJSON([]byte(`{"gesture":{}}`), cfg)
	if err != nil || cfg.Capture != c {
		t.Fatal("legacy import lost capture settings")
	}
	cfg, err = importFullConfigJSON([]byte(`{"gesture":{},"capture":{"capacity":-1,"prefix":"../path","scale":999,"shelfMode":"unknown"}}`), cfg)
	if err != nil {
		t.Fatal(err)
	}
	o := captureOptions(cfg.Capture)
	if o.Capacity != 1 || o.Prefix != "Tack" || o.Scale != 400 || o.ShelfMode != "off" || o.ShelfCorner != "topRight" || !o.DoubleCopy {
		t.Fatalf("unsafe settings: %+v", o)
	}
}

func TestCaptureShortcutConflict(t *testing.T) {
	c := config{ScreenCleanShortcut: "Super+Ctrl+F1"}
	for key, want := range map[string]bool{"Ctrl+Cmd+F1": false, "Super+Shift+F1": true, "a": false, "Shift+X": false, "F8": true} {
		if validCaptureKey(key, c) != want {
			t.Errorf("wrong validation for %s", key)
		}
	}
}
