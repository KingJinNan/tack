package battery

import "testing"

func TestSensorValue(t *testing.T) {
	for _, tc := range []struct {
		typ  string
		raw  []byte
		want float64
	}{
		{"flt ", []byte{0, 0, 0, 0}, 0},
		{"flt ", []byte{0, 0, 0x60, 0x42}, 56},
		{"sp78", []byte{50, 128}, 50.5},
		{"fpe2", []byte{0x24, 0x20}, 2312},
		{"ui8 ", []byte{2}, 2},
		{"flt ", []byte{1}, -1},
		{"bad ", nil, -1},
	} {
		if got := sensorValue(tc.raw, tc.typ); got != tc.want {
			t.Errorf("%q %x: got %v, want %v", tc.typ, tc.raw, got, tc.want)
		}
	}
}
