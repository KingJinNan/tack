// Package capture holds Tack's persistent screenshot preferences.
package capture

import (
	"path/filepath"
	"strings"
)

type Config struct {
	Shortcut       string `json:"shortcut"`
	PinShortcut    string `json:"pinShortcut"`
	ToggleShortcut string `json:"toggleShortcut"`
	ShelfShortcut  string `json:"shelfShortcut"`
	QRShortcut     string `json:"qrShortcut"`
	Directory      string `json:"directory"`
	Format         string `json:"format"`
	Prefix         string `json:"prefix"`
	ShelfMode      string `json:"shelfMode"`
	ShelfDisplay   string `json:"shelfDisplay"`
	ShelfCorner    string `json:"shelfCorner"`
	Quality        int    `json:"quality"`
	Scale          int    `json:"scale"`
	Opacity        int    `json:"opacity"`
	Duration       int    `json:"duration"`
	Capacity       int    `json:"capacity"`
	Border         bool   `json:"border"`
	Sound          bool   `json:"sound"`
	DoubleCopy     bool   `json:"doubleCopy"`
	DoubleSave     bool   `json:"doubleSave"`
	DoublePin      bool   `json:"doublePin"`
	DoubleRight    bool   `json:"doubleRight"`
	DisableRight   bool   `json:"disableRight"`
	Crosshair      bool   `json:"crosshair"`
	Magnifier      bool   `json:"magnifier"`
	Cursor         bool   `json:"cursor"`
	Hint           bool   `json:"hint"`
	Shadow         bool   `json:"shadow"`
	PinBorder      bool   `json:"pinBorder"`
	PinShadow      bool   `json:"pinShadow"`
	Rounded        bool   `json:"rounded"`
	DoubleClose    bool   `json:"doubleClose"`
	Restore        bool   `json:"restore"`
	Reverse        bool   `json:"reverse"`
	Hover          bool   `json:"hover"`
	RemoveOnDrop   bool   `json:"removeOnDrop"`
}

func DefaultConfig() Config {
	return Config{
		Directory: "~/Pictures/Tack", Prefix: "Tack", Format: "png", Quality: 90,
		Border: true, Sound: true, DoubleCopy: true, DoubleRight: true, Crosshair: true,
		Magnifier: true, Cursor: true, Hint: true, Scale: 100, Opacity: 100,
		PinShadow: true, DoubleClose: true, ShelfMode: "off", ShelfCorner: "topRight", Duration: 60, Capacity: 10,
	}
}

func NormalizeConfig(c Config) Config {
	if c == (Config{}) {
		return DefaultConfig()
	}
	if c.Format != "jpeg" {
		c.Format = "png"
	}
	switch c.ShelfCorner {
	case "topLeft", "bottomLeft", "bottomRight", "topRight":
	default:
		c.ShelfCorner = "topRight"
	}
	switch c.ShelfMode {
	case "preview", "mini", "off", "hanging":
	default:
		c.ShelfMode = DefaultConfig().ShelfMode
	}
	if !c.DoubleCopy && !c.DoublePin && !c.DoubleSave {
		c.DoubleCopy = true
	}
	c.Directory = strings.TrimSpace(c.Directory)
	if !filepath.IsAbs(c.Directory) && !strings.HasPrefix(c.Directory, "~/") {
		c.Directory = DefaultConfig().Directory
	}
	c.Prefix = strings.TrimSpace(c.Prefix)
	if c.Prefix == "" || strings.ContainsAny(c.Prefix, "/:\x00") {
		c.Prefix = "Tack"
	}
	c.Scale = max(10, min(400, c.Scale))
	c.Opacity = max(10, min(100, c.Opacity))
	c.Capacity = max(1, min(50, c.Capacity))
	c.Duration = max(0, min(86400, c.Duration))
	c.Quality = max(1, min(100, c.Quality))
	return c
}
